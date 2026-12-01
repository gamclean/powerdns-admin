require "test_helper"

class ModelsTest < ActiveSupport::TestCase
  test "PdnsServer encrypts api_key at rest and enforces single default" do
    s1 = PdnsServer.create!(name: "S1", base_url: "http://127.0.0.1:8081", server_id: "localhost", api_key: "secret-1", is_default: true)
    s2 = PdnsServer.create!(name: "S2", base_url: "http://127.0.0.1:8082", server_id: "localhost", api_key: "secret-2", is_default: true)

    assert_equal "secret-1", s1.reload.api_key
    assert_not s1.is_default?
    assert s2.reload.is_default?

    raw_cipher = ActiveRecord::Base.connection.select_value("SELECT api_key FROM pdns_servers WHERE id = #{s1.id}")
    assert_not_equal "secret-1", raw_cipher
  end

  test "AuditLog is immutable once persisted" do
    log = AuditLog.create!(action: "zone.create", target_type: "Zone", target_identifier: "example.com.")
    assert_raises(ActiveRecord::ReadOnlyRecord) do
      log.update!(action: "tampered")
    end
  end

  test "AppSetting casts integer, boolean, and json values" do
    AppSetting.set("default_ttl", 600, value_type: "integer")
    assert_equal 600, AppSetting.default_ttl

    AppSetting.set("feature_x", true, value_type: "boolean")
    assert_equal true, AppSetting.get("feature_x")

    AppSetting.set("allowed_record_types", %w[A AAAA TXT], value_type: "json")
    assert_equal %w[A AAAA TXT], AppSetting.allowed_record_types
  end

  test "filter_parameters filters api_key and password" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter(api_key: "super-secret", password: "changeme123", name: "Primary")
    assert_equal "[FILTERED]", filtered[:api_key]
    assert_equal "[FILTERED]", filtered[:password]
    assert_equal "Primary", filtered[:name]
  end
end
