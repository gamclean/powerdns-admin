require "test_helper"

class Powerdns::ClientTest < ActiveSupport::TestCase
  setup do
    @server = PdnsServer.create!(
      name: "Test PDNS",
      base_url: "http://pdns.test:8081",
      server_id: "localhost",
      api_key: "super-secret-key",
      default_nameservers: %w[ns1.example.com. ns2.example.com.]
    )
    @client = Powerdns::Client.new(@server)
    @base = "http://pdns.test:8081/api/v1/servers/localhost"
  end

  test "health_check sends X-API-Key header and parses JSON" do
    stub_request(:get, @base)
      .with(headers: { "X-Api-Key" => "super-secret-key", "Content-Type" => "application/json" })
      .to_return(status: 200, body: { id: "localhost", version: "4.9.1", daemon_type: "authoritative" }.to_json)

    res = @client.health_check
    assert_equal "4.9.1", res["version"]
    assert_equal "authoritative", res["daemon_type"]
  end

  test "list_zones and get_zone" do
    stub_request(:get, "#{@base}/zones")
      .to_return(status: 200, body: [ { id: "example.com.", name: "example.com.", kind: "Native" } ].to_json)

    zones = @client.list_zones
    assert_equal 1, zones.size
    assert_equal "example.com.", zones.first["name"]

    stub_request(:get, "#{@base}/zones/example.com.")
      .to_return(status: 200, body: { id: "example.com.", name: "example.com.", rrsets: [] }.to_json)

    zone = @client.get_zone("example.com.")
    assert_equal "example.com.", zone["name"]
  end

  test "create_zone, update_zone, patch_rrsets, delete_zone" do
    stub_request(:post, "#{@base}/zones")
      .to_return(status: 201, body: { id: "example.com.", name: "example.com.", kind: "Native" }.to_json)

    created = @client.create_zone(name: "example.com.", kind: "Native", nameservers: [ "ns1.example.com." ])
    assert_equal "example.com.", created["id"]

    stub_request(:put, "#{@base}/zones/example.com.").to_return(status: 204, body: "")
    assert_nil @client.update_zone("example.com.", { kind: "Master" })

    stub_request(:patch, "#{@base}/zones/example.com.").to_return(status: 204, body: "")
    assert_nil @client.patch_rrsets("example.com.", [ { name: "www.example.com.", type: "A", ttl: 3600, changetype: "REPLACE", records: [ { content: "1.2.3.4", disabled: false } ] } ])

    stub_request(:delete, "#{@base}/zones/example.com.").to_return(status: 204, body: "")
    assert_nil @client.delete_zone("example.com.")
  end

  test "notify, axfr_retrieve, rectify, config, statistics, flush_cache" do
    stub_request(:put, "#{@base}/zones/example.com./notify").to_return(status: 200, body: { result: "Notification queued" }.to_json)
    assert_equal "Notification queued", @client.notify_zone("example.com.")["result"]

    stub_request(:put, "#{@base}/zones/example.com./axfr-retrieve").to_return(status: 200, body: { result: "Added retrieval request" }.to_json)
    assert_equal "Added retrieval request", @client.axfr_retrieve("example.com.")["result"]

    stub_request(:put, "#{@base}/zones/example.com./rectify").to_return(status: 200, body: { result: "Rectified" }.to_json)
    assert_equal "Rectified", @client.rectify_zone("example.com.")["result"]

    stub_request(:get, "#{@base}/config").to_return(status: 200, body: [ { name: "api", value: "yes" } ].to_json)
    assert_equal "api", @client.server_config.first["name"]

    stub_request(:get, "#{@base}/statistics").to_return(status: 200, body: [ { name: "uptime", value: "1234" } ].to_json)
    assert_equal "uptime", @client.server_statistics.first["name"]

    stub_request(:put, "#{@base}/cache/flush?domain=example.com.").to_return(status: 200, body: { count: 4, result: "Flushed cache." }.to_json)
    assert_equal 4, @client.flush_cache("example.com")["count"]
  end

  test "raises NotFoundError on 404" do
    stub_request(:get, "#{@base}/zones/missing.com.")
      .to_return(status: 404, body: { error: "Could not find domain 'missing.com.'" }.to_json)

    err = assert_raises(Powerdns::NotFoundError) { @client.get_zone("missing.com.") }
    assert_equal 404, err.status
    assert_includes err.message, "Could not find domain"
  end

  test "raises ApiError on 422 with parsed error message" do
    stub_request(:patch, "#{@base}/zones/example.com.")
      .to_return(status: 422, body: { error: "RRset www.example.com. IN A: invalid IP" }.to_json)

    err = assert_raises(Powerdns::ApiError) { @client.patch_rrsets("example.com.", []) }
    assert_equal 422, err.status
    assert_includes err.message, "invalid IP"
  end

  test "raises ConnectionError on timeout or connection failure" do
    stub_request(:get, @base).to_timeout

    err = assert_raises(Powerdns::ConnectionError) { @client.health_check }
    assert_includes err.message, "Test PDNS"
  end
end
