require "test_helper"

class SecurityHardeningTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @operator = users(:two)
    @viewer = users(:viewer)

    @server = PdnsServer.create!(
      name: "Secure PDNS",
      base_url: "http://pdns.test:8081",
      server_id: "localhost",
      api_key: "ultra-secret-pdns-key-999",
      default_nameservers: %w[ns1.example.com.],
      is_default: true
    )
    @base = "http://pdns.test:8081/api/v1/servers/localhost"
  end

  test "all protected routes reject unauthenticated requests" do
    [
      root_path,
      zones_path,
      templates_path,
      audit_logs_path,
      settings_servers_path,
      settings_users_path,
      settings_app_path,
      settings_diagnostics_path
    ].each do |path|
      get path
      assert_redirected_to new_session_path, "Expected #{path} to require authentication"
    end
  end

  test "inactive users cannot sign in and active sessions are terminated upon deactivation" do
    @viewer.update!(active: false)
    post session_path, params: { email_address: @viewer.email_address, password: "password" }
    assert_redirected_to new_session_path
    assert_includes flash[:alert], "inactive"

    @viewer.update!(active: true)
    sign_in_as(@viewer)
    @viewer.update!(active: false)

    get templates_path
    assert_redirected_to new_session_path
    assert_includes flash[:alert], "deactivated"
  end

  test "API key is never leaked in server settings HTML or audit logs" do
    sign_in_as(@admin)

    get settings_servers_path
    assert_response :success
    assert_not_includes response.body, "ultra-secret-pdns-key-999"

    get edit_settings_server_path(@server)
    assert_response :success
    assert_not_includes response.body, "ultra-secret-pdns-key-999"

    patch settings_server_path(@server), params: { pdns_server: { name: "Renamed PDNS" } }
    assert_redirected_to settings_servers_path

    log = AuditLog.last
    assert_not_includes log.before_state.to_json, "ultra-secret-pdns-key-999"
    assert_not_includes log.after_state.to_json, "ultra-secret-pdns-key-999"
  end

  test "XSS payloads in audit logs and zone data are HTML-escaped" do
    sign_in_as(@admin)
    xss_payload = '<script>alert("xss")</script>'
    AuditLog.create!(
      user: @admin,
      action: "zone.create",
      target_type: "Zone",
      target_identifier: xss_payload
    )

    get audit_logs_path
    assert_response :success
    assert_not_includes response.body, xss_payload
    assert_includes response.body, "&lt;script&gt;alert(&quot;xss&quot;)&lt;/script&gt;"
  end

  test "SQL injection payload in audit log target search is safely parameterized" do
    sign_in_as(@admin)
    AuditLog.create!(user: @admin, action: "zone.create", target_type: "Zone", target_identifier: "safe.example.com.")

    get audit_logs_path, params: { target: "' OR '1'='1" }
    assert_response :success
    assert_not_includes response.body, "safe.example.com."
  end

  test "admin cannot demote, deactivate, or delete themselves" do
    sign_in_as(@admin)

    patch settings_user_path(@admin), params: { user: { role: "viewer", active: "true" } }
    assert_redirected_to edit_settings_user_path(@admin)
    assert @admin.reload.admin?

    patch settings_user_path(@admin), params: { user: { role: "admin", active: "false" } }
    assert_redirected_to edit_settings_user_path(@admin)
    assert @admin.reload.active?

    delete settings_user_path(@admin)
    assert_redirected_to settings_users_path
    assert User.exists?(@admin.id)
  end

  test "response includes standard Rails security headers" do
    get new_session_path
    assert_response :success
    assert_equal "SAMEORIGIN", response.headers["X-Frame-Options"]
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]
    assert_equal "strict-origin-when-cross-origin", response.headers["Referrer-Policy"]
  end

  test "Powerdns::Client URL-encodes path segments to prevent path traversal" do
    stub_request(:get, "#{@base}/zones/..%2Fconfig")
      .to_return(status: 404, body: { error: "Not Found" }.to_json)

    assert_raises(Powerdns::NotFoundError) do
      Powerdns::Client.new(@server).get_zone("../config")
    end
  end
end
