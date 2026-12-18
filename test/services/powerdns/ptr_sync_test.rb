require "test_helper"

class Powerdns::PtrSyncTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @server = PdnsServer.create!(
      name: "PTR Test PDNS",
      base_url: "http://pdns.test:8081",
      server_id: "localhost",
      api_key: "secret-key",
      default_nameservers: %w[ns1.example.com. ns2.example.com.]
    )
    @mutator = Powerdns::ZoneMutator.new(pdns_server: @server, user: @user, ip_address: "127.0.0.1")
    @sync = Powerdns::PtrSync.new(mutator: @mutator)
    @base = "http://pdns.test:8081/api/v1/servers/localhost"
  end

  test "computes PTR FQDN and suggested reverse zone for IPv4 and IPv6" do
    assert_equal "10.2.0.192.in-addr.arpa.", Powerdns::PtrSync.ptr_fqdn_for("192.0.2.10")
    assert_equal "2.0.192.in-addr.arpa.", Powerdns::PtrSync.suggested_reverse_zone_for("192.0.2.10")

    assert_equal "1.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.8.b.d.0.1.0.0.2.ip6.arpa.",
                 Powerdns::PtrSync.ptr_fqdn_for("2001:db8::1")
    assert_equal "0.0.0.0.0.0.0.0.8.b.d.0.1.0.0.2.ip6.arpa.",
                 Powerdns::PtrSync.suggested_reverse_zone_for("2001:db8::1")
  end

  test "automatically adds PTR when matching reverse zone exists" do
    stub_request(:get, "#{@base}/zones")
      .to_return(status: 200, body: [
        { id: "example.com.", name: "example.com.", kind: "Native" },
        { id: "2.0.192.in-addr.arpa.", name: "2.0.192.in-addr.arpa.", kind: "Native" }
      ].to_json)

    stub_request(:get, "#{@base}/zones/2.0.192.in-addr.arpa.")
      .to_return(status: 200, body: { id: "2.0.192.in-addr.arpa.", name: "2.0.192.in-addr.arpa.", rrsets: [] }.to_json)

    patch_stub = stub_request(:patch, "#{@base}/zones/2.0.192.in-addr.arpa.")
      .with(body: hash_including(
        "rrsets" => [
          hash_including(
            "name" => "10.2.0.192.in-addr.arpa.",
            "type" => "PTR",
            "ttl" => 3600,
            "changetype" => "REPLACE",
            "records" => [ { "content" => "web.example.com.", "disabled" => false } ]
          )
        ]
      ))
      .to_return(status: 204, body: "")

    result = @sync.sync(
      forward_fqdn: "web.example.com.",
      record_type: "A",
      ttl: 3600,
      records: [ { "content" => "192.0.2.10", "disabled" => false } ]
    )

    assert_requested patch_stub
    assert_equal 1, result.created.size
    assert_equal "2.0.192.in-addr.arpa.", result.created.first[:reverse_zone]
    assert_empty result.missing_zones
  end

  test "returns missing reverse zone when no matching reverse zone exists" do
    stub_request(:get, "#{@base}/zones")
      .to_return(status: 200, body: [ { id: "example.com.", name: "example.com.", kind: "Native" } ].to_json)

    result = @sync.sync(
      forward_fqdn: "web.example.com.",
      record_type: "A",
      ttl: 3600,
      records: [ { "content" => "192.0.2.10", "disabled" => false } ]
    )

    assert_empty result.created
    assert_equal 1, result.missing_zones.size
    assert_equal "2.0.192.in-addr.arpa.", result.missing_zones.first["reverse_zone"]
    assert_equal "10.2.0.192.in-addr.arpa.", result.missing_zones.first["ptrs"].first["ptr_name"]
    assert_equal "web.example.com.", result.missing_zones.first["ptrs"].first["target"]
  end

  test "create_reverse_zone_and_ptrs creates the zone and patches PTR records" do
    stub_request(:get, "#{@base}/zones")
      .to_return(status: 200, body: [].to_json)

    create_stub = stub_request(:post, "#{@base}/zones")
      .with(body: hash_including("name" => "2.0.192.in-addr.arpa.", "kind" => "Native"))
      .to_return(status: 201, body: { id: "2.0.192.in-addr.arpa.", name: "2.0.192.in-addr.arpa.", kind: "Native" }.to_json)

    stub_request(:get, "#{@base}/zones/2.0.192.in-addr.arpa.")
      .to_return(status: 200, body: { id: "2.0.192.in-addr.arpa.", name: "2.0.192.in-addr.arpa.", rrsets: [] }.to_json)

    patch_stub = stub_request(:patch, "#{@base}/zones/2.0.192.in-addr.arpa.")
      .to_return(status: 204, body: "")

    assert_difference -> { AuditLog.count }, 2 do
      @sync.create_reverse_zone_and_ptrs(
        reverse_zone: "2.0.192.in-addr.arpa.",
        ptrs: [ { "ptr_name" => "10.2.0.192.in-addr.arpa.", "target" => "web.example.com.", "ttl" => 3600 } ]
      )
    end

    assert_requested create_stub
    assert_requested patch_stub
  end

  test "find_existing_ptrs returns matching PTRs and skips PTRs pointing to other hostnames" do
    stub_request(:get, "#{@base}/zones")
      .to_return(status: 200, body: [
        { id: "example.com.", name: "example.com.", kind: "Native" },
        { id: "2.0.192.in-addr.arpa.", name: "2.0.192.in-addr.arpa.", kind: "Native" }
      ].to_json)

    stub_request(:get, "#{@base}/zones/2.0.192.in-addr.arpa.")
      .to_return(status: 200, body: {
        id: "2.0.192.in-addr.arpa.",
        name: "2.0.192.in-addr.arpa.",
        rrsets: [
          {
            name: "10.2.0.192.in-addr.arpa.",
            type: "PTR",
            ttl: 3600,
            records: [ { content: "web.example.com.", disabled: false } ]
          },
          {
            name: "20.2.0.192.in-addr.arpa.",
            type: "PTR",
            ttl: 3600,
            records: [ { content: "other.example.com.", disabled: false } ]
          }
        ]
      }.to_json)

    matches = @sync.find_existing_ptrs(
      forward_fqdn: "web.example.com.",
      record_type: "A",
      records: [
        { "content" => "192.0.2.10", "disabled" => false },
        { "content" => "192.0.2.20", "disabled" => false },
        { "content" => "192.0.2.30", "disabled" => false }
      ]
    )

    assert_equal 1, matches.size
    assert_equal "2.0.192.in-addr.arpa.", matches.first["reverse_zone"]
    assert_equal 1, matches.first["ptrs"].size
    assert_equal "10.2.0.192.in-addr.arpa.", matches.first["ptrs"].first["ptr_name"]
    assert_equal "web.example.com.", matches.first["ptrs"].first["target"]
    assert_equal "192.0.2.10", matches.first["ptrs"].first["ip"]
  end

  test "delete_ptrs deletes the PTR RRset when no other targets remain" do
    stub_request(:get, "#{@base}/zones/2.0.192.in-addr.arpa.")
      .to_return(status: 200, body: {
        id: "2.0.192.in-addr.arpa.",
        name: "2.0.192.in-addr.arpa.",
        rrsets: [
          {
            name: "10.2.0.192.in-addr.arpa.",
            type: "PTR",
            ttl: 3600,
            records: [ { content: "web.example.com.", disabled: false } ]
          }
        ]
      }.to_json)

    delete_stub = stub_request(:patch, "#{@base}/zones/2.0.192.in-addr.arpa.")
      .with(body: hash_including(
        "rrsets" => [
          hash_including(
            "name" => "10.2.0.192.in-addr.arpa.",
            "type" => "PTR",
            "changetype" => "DELETE"
          )
        ]
      ))
      .to_return(status: 204, body: "")

    deleted = nil
    assert_difference -> { AuditLog.count }, 1 do
      deleted = @sync.delete_ptrs(
        reverse_zone: "2.0.192.in-addr.arpa.",
        ptrs: [ { "ptr_name" => "10.2.0.192.in-addr.arpa.", "target" => "web.example.com." } ]
      )
    end

    assert_equal 1, deleted
    assert_requested delete_stub
  end

  test "delete_ptrs preserves other PTR targets when an IP has multiple PTR records" do
    stub_request(:get, "#{@base}/zones/2.0.192.in-addr.arpa.")
      .to_return(status: 200, body: {
        id: "2.0.192.in-addr.arpa.",
        name: "2.0.192.in-addr.arpa.",
        rrsets: [
          {
            name: "10.2.0.192.in-addr.arpa.",
            type: "PTR",
            ttl: 3600,
            records: [
              { content: "web.example.com.", disabled: false },
              { content: "mail.example.com.", disabled: false }
            ]
          }
        ]
      }.to_json)

    replace_stub = stub_request(:patch, "#{@base}/zones/2.0.192.in-addr.arpa.")
      .with(body: hash_including(
        "rrsets" => [
          hash_including(
            "name" => "10.2.0.192.in-addr.arpa.",
            "type" => "PTR",
            "ttl" => 3600,
            "changetype" => "REPLACE",
            "records" => [ { "content" => "mail.example.com.", "disabled" => false } ]
          )
        ]
      ))
      .to_return(status: 204, body: "")

    deleted = @sync.delete_ptrs(
      reverse_zone: "2.0.192.in-addr.arpa.",
      ptrs: [ { "ptr_name" => "10.2.0.192.in-addr.arpa.", "target" => "web.example.com." } ]
    )

    assert_equal 1, deleted
    assert_requested replace_stub
  end
end
