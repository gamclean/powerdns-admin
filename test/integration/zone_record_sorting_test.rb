require "test_helper"

class ZoneRecordSortingTest < ActionDispatch::IntegrationTest
  setup do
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

    stub_request(:get, "#{@base}/zones/example.com.").to_return(
      status: 200,
      body: {
        id: "example.com.",
        name: "example.com.",
        kind: "Master",
        serial: 2026121801,
        rrsets: [
          {
            name: "www.example.com.",
            type: "A",
            ttl: 300,
            records: [ { content: "192.0.2.20", disabled: false } ],
            comments: [ { content: "Web frontend" } ]
          },
          {
            name: "api.example.com.",
            type: "A",
            ttl: 3600,
            records: [ { content: "192.0.2.5", disabled: true } ],
            comments: [ { content: "API backend" } ]
          },
          {
            name: "mail.example.com.",
            type: "MX",
            ttl: 600,
            records: [ { content: "10 mail.example.com.", disabled: false } ],
            comments: []
          },
          {
            name: "example.com.",
            type: "SOA",
            ttl: 86400,
            records: [ { content: "ns1.example.com. hostmaster.example.com. 1 3600 600 86400 300", disabled: false } ],
            comments: []
          }
        ]
      }.to_json
    )

    sign_in_as(@viewer)
  end

  test "sorts zone records by ttl ascending and descending" do
    get zone_path("example.com."), params: { sort: "ttl", dir: "asc" }
    assert_response :success
    assert_equal [ "www.example.com.", "mail.example.com.", "api.example.com.", "example.com." ], rendered_rrset_names
    assert_select 'th[aria-sort="ascending"]', text: /TTL/

    get zone_path("example.com."), params: { sort: "ttl", dir: "desc" }
    assert_response :success
    assert_equal [ "example.com.", "api.example.com.", "mail.example.com.", "www.example.com." ], rendered_rrset_names
    assert_select 'th[aria-sort="descending"]', text: /TTL/
  end

  test "sorts zone records by record content with numeric IP ordering" do
    get zone_path("example.com."), params: { sort: "records", dir: "asc" }
    assert_response :success
    assert_equal [ "api.example.com.", "www.example.com.", "mail.example.com.", "example.com." ], rendered_rrset_names

    get zone_path("example.com."), params: { sort: "records", dir: "desc" }
    assert_response :success
    assert_equal [ "example.com.", "mail.example.com.", "www.example.com.", "api.example.com." ], rendered_rrset_names
  end

  test "sorts zone records by type, status, and comments" do
    get zone_path("example.com."), params: { sort: "type", dir: "desc" }
    assert_response :success
    assert_equal [ "example.com.", "mail.example.com.", "api.example.com.", "www.example.com." ], rendered_rrset_names

    get zone_path("example.com."), params: { sort: "status", dir: "desc" }
    assert_response :success
    assert_equal "api.example.com.", rendered_rrset_names.first

    get zone_path("example.com."), params: { sort: "comments", dir: "asc" }
    assert_response :success
    assert_equal [ "api.example.com.", "www.example.com.", "example.com.", "mail.example.com." ], rendered_rrset_names
  end

  test "preserves search and type filters in column sort links and shows reset on custom sort" do
    get zone_path("example.com."), params: { q: "192.0.2", type: "A", sort: "records", dir: "desc" }
    assert_response :success
    assert_equal [ "www.example.com.", "api.example.com." ], rendered_rrset_names

    # Active Records column header link should toggle back to asc while preserving q and type
    assert_select 'thead a[href*="sort=records"][href*="dir=asc"][href*="q=192.0.2"][href*="type=A"]'
    # Reset link should be visible
    assert_select "a", text: "Reset"
  end

  test "falls back safely when invalid sort parameters are provided" do
    get zone_path("example.com."), params: { sort: "nonexistent", dir: "invalid" }
    assert_response :success
    assert_equal [ "example.com.", "api.example.com.", "mail.example.com.", "www.example.com." ], rendered_rrset_names
    assert_select 'th[aria-sort="ascending"]', text: /Name/
  end

  private

  def rendered_rrset_names
    css_select("tbody tr td:first-child").map { |td| td["title"] }
  end
end
