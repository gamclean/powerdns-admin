require "test_helper"

class Powerdns::ZoneMutatorTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @server = PdnsServer.create!(
      name: "Mutator PDNS",
      base_url: "http://pdns.test:8081",
      server_id: "localhost",
      api_key: "secret-key",
      default_nameservers: %w[ns1.example.com.]
    )
    @mutator = Powerdns::ZoneMutator.new(pdns_server: @server, user: @user, ip_address: "127.0.0.1")
    @base = "http://pdns.test:8081/api/v1/servers/localhost"
  end

  test "create_zone normalizes name and writes AuditLog" do
    stub_request(:post, "#{@base}/zones")
      .to_return(status: 201, body: { id: "example.com.", name: "example.com.", kind: "Native" }.to_json)

    assert_difference -> { AuditLog.count }, 1 do
      @mutator.create_zone({ name: "example.com", kind: "Native", nameservers: [ "ns1.example.com" ] })
    end

    log = AuditLog.last
    assert_equal "zone.create", log.action
    assert_equal "Zone", log.target_type
    assert_equal "example.com.", log.target_identifier
    assert_equal @user, log.user
    assert_equal @server, log.pdns_server
    assert_equal "127.0.0.1", log.ip_address
  end

  test "patch_rrsets normalizes, validates, patches, and writes AuditLog with before/after state" do
    before_zone = {
      id: "example.com.",
      name: "example.com.",
      rrsets: [
        { name: "www.example.com.", type: "A", ttl: 3600, records: [ { content: "192.0.2.1", disabled: false } ] }
      ]
    }
    after_zone = {
      id: "example.com.",
      name: "example.com.",
      rrsets: [
        { name: "www.example.com.", type: "A", ttl: 600, records: [ { content: "192.0.2.2", disabled: false } ] }
      ]
    }

    stub_request(:get, "#{@base}/zones/example.com.")
      .to_return({ status: 200, body: before_zone.to_json }, { status: 200, body: after_zone.to_json })
    stub_request(:patch, "#{@base}/zones/example.com.").to_return(status: 204, body: "")

    assert_difference -> { AuditLog.count }, 1 do
      @mutator.patch_rrsets("example.com.", [
        { name: "www", type: "A", ttl: 600, changetype: "REPLACE", records: [ { content: "192.0.2.2", disabled: false } ] }
      ])
    end

    log = AuditLog.last
    assert_equal "rrset.update", log.action
    assert_equal "www.example.com. [A]", log.target_identifier
    assert_equal "192.0.2.1", log.before_state.first["records"].first["content"]
    assert_equal "192.0.2.2", log.after_state.first["records"].first["content"]
  end

  test "apply_template patches normalized template records and logs template.apply" do
    template = RecordTemplate.create!(name: "Web Starter")
    template.record_template_items.create!(name: "@", record_type: "A", ttl: 3600, content: "192.0.2.10")
    template.record_template_items.create!(name: "@", record_type: "TXT", ttl: 3600, content: "v=spf1 mx -all")

    before_zone = { id: "example.com.", name: "example.com.", rrsets: [] }
    after_zone = {
      id: "example.com.",
      name: "example.com.",
      rrsets: [
        { name: "example.com.", type: "A", ttl: 3600, records: [ { content: "192.0.2.10", disabled: false } ] },
        { name: "example.com.", type: "TXT", ttl: 3600, records: [ { content: '"v=spf1 mx -all"', disabled: false } ] }
      ]
    }

    stub_request(:get, "#{@base}/zones/example.com.")
      .to_return({ status: 200, body: before_zone.to_json }, { status: 200, body: after_zone.to_json })
    stub_request(:patch, "#{@base}/zones/example.com.").to_return(status: 204, body: "")

    assert_difference -> { AuditLog.count }, 1 do
      @mutator.apply_template("example.com.", template)
    end

    log = AuditLog.last
    assert_equal "template.apply", log.action
    assert_includes log.target_identifier, "Web Starter"
    assert_equal 2, log.after_state.size
  end

  test "delete_zone captures before_state and writes AuditLog" do
    stub_request(:get, "#{@base}/zones/example.com.")
      .to_return(status: 200, body: { id: "example.com.", name: "example.com.", kind: "Native" }.to_json)
    stub_request(:delete, "#{@base}/zones/example.com.").to_return(status: 204, body: "")

    assert_difference -> { AuditLog.count }, 1 do
      @mutator.delete_zone("example.com.")
    end

    log = AuditLog.last
    assert_equal "zone.delete", log.action
    assert_equal "example.com.", log.before_state["name"]
    assert_nil log.after_state
  end
end
