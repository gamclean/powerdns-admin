require "test_helper"

class AuthorizationAndFlowsTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @operator = users(:two)
    @viewer = users(:viewer)

    @server = PdnsServer.create!(
      name: "Primary Test",
      base_url: "http://pdns.test:8081",
      server_id: "localhost",
      api_key: "test-api-key",
      default_nameservers: %w[ns1.example.com.],
      is_default: true
    )
    @base = "http://pdns.test:8081/api/v1/servers/localhost"
  end

  test "unauthenticated users are redirected to login" do
    get root_path
    assert_redirected_to new_session_path

    get zones_path
    assert_redirected_to new_session_path
  end

  test "viewer can read dashboard, zones, templates, audit logs, and diagnostics but cannot mutate or access admin settings" do
    sign_in_as(@viewer)

    stub_request(:get, @base).to_return(status: 200, body: { version: "4.9.1", daemon_type: "authoritative" }.to_json)
    stub_request(:get, "#{@base}/zones").to_return(status: 200, body: [ { id: "example.com.", name: "example.com.", kind: "Native", serial: 1 } ].to_json)
    stub_request(:get, "#{@base}/statistics").to_return(status: 200, body: [ { name: "uptime", value: "3600" } ].to_json)
    stub_request(:get, "#{@base}/config").to_return(status: 200, body: [ { name: "api", value: "yes" } ].to_json)

    get root_path
    assert_response :success

    get zones_path
    assert_response :success
    assert_includes response.body, "example.com."

    get templates_path
    assert_response :success

    get audit_logs_path
    assert_response :success

    get settings_diagnostics_path
    assert_response :success

    # Viewer blocked from mutations
    post zones_path, params: { name: "blocked.com", kind: "Native" }
    assert_redirected_to root_path

    post flush_cache_settings_diagnostics_path, params: { domain: "example.com." }
    assert_redirected_to root_path

    # Viewer blocked from admin settings
    get settings_servers_path
    assert_redirected_to root_path

    get settings_users_path
    assert_redirected_to root_path

    get settings_app_path
    assert_redirected_to root_path
  end

  test "operator can create zone, edit RRsets, and manage templates, but cannot access admin settings" do
    sign_in_as(@operator)

    # Blocked from admin settings
    get settings_servers_path
    assert_redirected_to root_path

    get settings_users_path
    assert_redirected_to root_path

    # Allowed to create a zone
    stub_request(:post, "#{@base}/zones")
      .to_return(status: 201, body: { id: "newzone.com.", name: "newzone.com.", kind: "Native" }.to_json)

    assert_difference -> { AuditLog.count }, 1 do
      post zones_path, params: { name: "newzone.com", kind: "Native", nameservers: "ns1.example.com." }
    end
    assert_redirected_to zone_path("newzone.com.")

    # Allowed to patch RRset
    stub_request(:get, "#{@base}/zones")
      .to_return(status: 200, body: [ { id: "newzone.com.", name: "newzone.com.", kind: "Native" } ].to_json)
    stub_request(:get, "#{@base}/zones/newzone.com.")
      .to_return(status: 200, body: { id: "newzone.com.", name: "newzone.com.", kind: "Native", rrsets: [] }.to_json)
    stub_request(:patch, "#{@base}/zones/newzone.com.").to_return(status: 204, body: "")

    assert_difference -> { AuditLog.count }, 1 do
      post zone_rrsets_path("newzone.com."), params: {
        name: "www",
        type: "A",
        ttl: 3600,
        records: { "0" => { content: "192.0.2.55", disabled: "false" } }
      }
    end
    assert_redirected_to zone_path("newzone.com.")

    # Missing reverse zone prompt should be shown on zone page
    follow_redirect!
    assert_includes response.body, "2.0.192.in-addr.arpa."
    assert_includes response.body, "Create Reverse Zone &amp; Add PTR"

    # Confirming creation creates reverse zone and adds PTR
    stub_request(:post, "#{@base}/zones")
      .with(body: hash_including("name" => "2.0.192.in-addr.arpa."))
      .to_return(status: 201, body: { id: "2.0.192.in-addr.arpa.", name: "2.0.192.in-addr.arpa.", kind: "Native" }.to_json)
    stub_request(:get, "#{@base}/zones/2.0.192.in-addr.arpa.")
      .to_return(status: 200, body: { id: "2.0.192.in-addr.arpa.", name: "2.0.192.in-addr.arpa.", rrsets: [] }.to_json)
    stub_request(:patch, "#{@base}/zones/2.0.192.in-addr.arpa.").to_return(status: 204, body: "")

    assert_difference -> { AuditLog.count }, 2 do
      post create_ptr_zone_zone_path("newzone.com."), params: { reverse_zone: "2.0.192.in-addr.arpa." }
    end
    assert_redirected_to zone_path("newzone.com.")
    assert_includes flash[:notice], "Created reverse zone '2.0.192.in-addr.arpa.'"
  end

  test "admin can manage servers, test connection, update app settings, and manage users" do
    sign_in_as(@admin)

    get settings_servers_path
    assert_response :success

    stub_request(:get, @base).to_return(status: 200, body: { version: "4.9.1", daemon_type: "authoritative" }.to_json)
    post test_connection_settings_server_path(@server)
    assert_redirected_to settings_servers_path
    assert_equal "ok", @server.reload.last_health_status

    patch settings_app_path, params: { default_ttl: 1800, audit_log_retention_days: 30, allowed_record_types: %w[A AAAA TXT] }
    assert_redirected_to settings_app_path
    assert_equal 1800, AppSetting.default_ttl

    get settings_users_path
    assert_response :success
  end

  test "zone delete requires matching domain confirmation" do
    sign_in_as(@admin)

    delete zone_path("example.com."), params: { confirm_domain: "wrong.com" }
    assert_redirected_to zones_path
    assert_includes flash[:alert], "did not match"

    stub_request(:get, "#{@base}/zones/example.com.")
      .to_return(status: 200, body: { id: "example.com.", name: "example.com.", kind: "Native" }.to_json)
    stub_request(:delete, "#{@base}/zones/example.com.").to_return(status: 204, body: "")

    delete zone_path("example.com."), params: { confirm_domain: "example.com" }
    assert_redirected_to zones_path
    assert_includes flash[:notice], "deleted"
  end

  test "zones index and zone detail support regex search and handle invalid regex gracefully" do
    sign_in_as(@viewer)

    stub_request(:get, "#{@base}/zones").to_return(status: 200, body: [
      { id: "example.com.", name: "example.com.", kind: "Master", serial: 1 },
      { id: "corp.internal.", name: "corp.internal.", kind: "Native", serial: 2 },
      { id: "2.0.192.in-addr.arpa.", name: "2.0.192.in-addr.arpa.", kind: "Native", serial: 3 }
    ].to_json)

    get zones_path, params: { q: '\.arpa\.$', regex: "1" }
    assert_response :success
    assert_includes response.body, "2.0.192.in-addr.arpa."
    assert_not_includes response.body, "corp.internal."

    get zones_path, params: { q: "[invalid", regex: "1" }
    assert_response :success
    assert_includes response.body, "Invalid regular expression"

    stub_request(:get, "#{@base}/zones/example.com.").to_return(status: 200, body: {
      id: "example.com.",
      name: "example.com.",
      kind: "Master",
      serial: 1,
      rrsets: [
        { name: "www.example.com.", type: "A", ttl: 300, records: [ { content: "192.0.2.10", disabled: false } ] },
        { name: "mail.example.com.", type: "A", ttl: 300, records: [ { content: "192.0.2.20", disabled: false } ] },
        { name: "api.example.com.", type: "A", ttl: 300, records: [ { content: "198.51.100.5", disabled: false } ] }
      ]
    }.to_json)

    get zone_path("example.com."), params: { q: "^(www|mail)$", regex: "1" }
    assert_response :success
    assert_includes response.body, "192.0.2.10"
    assert_includes response.body, "192.0.2.20"
    assert_not_includes response.body, "198.51.100.5"

    get zone_path("example.com."), params: { q: "^198\\.51\\.100\\.", regex: "1" }
    assert_response :success
    assert_includes response.body, "198.51.100.5"
    assert_not_includes response.body, "192.0.2.10"

    get zone_path("example.com."), params: { q: "(unclosed", regex: "1" }
    assert_response :success
    assert_includes response.body, "Invalid regular expression"
  end
end
