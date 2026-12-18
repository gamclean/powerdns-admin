require "test_helper"

class PtrDeletionPromptTest < ActionDispatch::IntegrationTest
  setup do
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

  test "deleting an A record with a matching PTR prompts user and deletes PTR when confirmed" do
    sign_in_as(@operator)

    forward_zone_with_a = {
      id: "example.com.",
      name: "example.com.",
      kind: "Native",
      rrsets: [
        {
          name: "www.example.com.",
          type: "A",
          ttl: 3600,
          records: [ { content: "192.0.2.55", disabled: false } ]
        }
      ]
    }.to_json

    forward_zone_after_delete = {
      id: "example.com.",
      name: "example.com.",
      kind: "Native",
      rrsets: []
    }.to_json

    reverse_zone_with_ptr = {
      id: "2.0.192.in-addr.arpa.",
      name: "2.0.192.in-addr.arpa.",
      kind: "Native",
      rrsets: [
        {
          name: "55.2.0.192.in-addr.arpa.",
          type: "PTR",
          ttl: 3600,
          records: [ { content: "www.example.com.", disabled: false } ]
        }
      ]
    }.to_json

    stub_request(:get, "#{@base}/zones/example.com.")
      .to_return(
        { status: 200, body: forward_zone_with_a },
        { status: 200, body: forward_zone_with_a },
        { status: 200, body: forward_zone_after_delete }
      )
    stub_request(:patch, "#{@base}/zones/example.com.").to_return(status: 204, body: "")
    stub_request(:get, "#{@base}/zones")
      .to_return(status: 200, body: [
        { id: "example.com.", name: "example.com.", kind: "Native" },
        { id: "2.0.192.in-addr.arpa.", name: "2.0.192.in-addr.arpa.", kind: "Native" }
      ].to_json)
    stub_request(:get, "#{@base}/zones/2.0.192.in-addr.arpa.")
      .to_return(status: 200, body: reverse_zone_with_ptr)

    assert_difference -> { AuditLog.count }, 1 do
      delete zone_rrset_path("example.com.", "rrset", name: "www.example.com.", type: "A")
    end
    assert_redirected_to zone_path("example.com.")

    follow_redirect!
    assert_response :success
    assert_includes response.body, "Matching PTR record found in"
    assert_includes response.body, "2.0.192.in-addr.arpa."
    assert_includes response.body, "55.2.0.192.in-addr.arpa."
    assert_includes response.body, "Yes, Delete PTR Record"
    assert_includes response.body, "No, Keep PTR"

    ptr_delete_stub = stub_request(:patch, "#{@base}/zones/2.0.192.in-addr.arpa.")
      .with(body: hash_including(
        "rrsets" => [
          hash_including(
            "name" => "55.2.0.192.in-addr.arpa.",
            "type" => "PTR",
            "changetype" => "DELETE"
          )
        ]
      ))
      .to_return(status: 204, body: "")

    assert_difference -> { AuditLog.count }, 1 do
      post delete_ptr_records_zone_path("example.com."), params: { reverse_zone: "2.0.192.in-addr.arpa." }
    end

    assert_requested ptr_delete_stub
    assert_redirected_to zone_path("example.com.")
    assert_includes flash[:notice], "Deleted 1 PTR record from '2.0.192.in-addr.arpa.'."

    follow_redirect!
    assert_not_includes response.body, "Yes, Delete PTR Record"
  end

  test "dismissing PTR deletion prompt clears prompt without deleting the PTR record" do
    sign_in_as(@operator)

    stub_request(:get, "#{@base}/zones/example.com.")
      .to_return(status: 200, body: {
        id: "example.com.",
        name: "example.com.",
        kind: "Native",
        rrsets: [
          { name: "www.example.com.", type: "A", ttl: 3600, records: [ { content: "192.0.2.55", disabled: false } ] }
        ]
      }.to_json)
    stub_request(:patch, "#{@base}/zones/example.com.").to_return(status: 204, body: "")
    stub_request(:get, "#{@base}/zones")
      .to_return(status: 200, body: [ { id: "2.0.192.in-addr.arpa.", name: "2.0.192.in-addr.arpa.", kind: "Native" } ].to_json)
    stub_request(:get, "#{@base}/zones/2.0.192.in-addr.arpa.")
      .to_return(status: 200, body: {
        id: "2.0.192.in-addr.arpa.",
        name: "2.0.192.in-addr.arpa.",
        rrsets: [
          { name: "55.2.0.192.in-addr.arpa.", type: "PTR", ttl: 3600, records: [ { content: "www.example.com.", disabled: false } ] }
        ]
      }.to_json)

    delete zone_rrset_path("example.com.", "rrset", name: "www.example.com.", type: "A")
    follow_redirect!
    assert_includes response.body, "Yes, Delete PTR Record"

    post dismiss_ptr_delete_prompt_zone_path("example.com."), params: { reverse_zone: "2.0.192.in-addr.arpa." }
    assert_redirected_to zone_path("example.com.")

    follow_redirect!
    assert_not_includes response.body, "Yes, Delete PTR Record"
    assert_not_requested :patch, "#{@base}/zones/2.0.192.in-addr.arpa."
  end

  test "deleting an A record with no matching PTR does not prompt" do
    sign_in_as(@operator)

    stub_request(:get, "#{@base}/zones/example.com.")
      .to_return(status: 200, body: {
        id: "example.com.",
        name: "example.com.",
        kind: "Native",
        rrsets: [
          { name: "www.example.com.", type: "A", ttl: 3600, records: [ { content: "192.0.2.99", disabled: false } ] }
        ]
      }.to_json)
    stub_request(:patch, "#{@base}/zones/example.com.").to_return(status: 204, body: "")
    stub_request(:get, "#{@base}/zones")
      .to_return(status: 200, body: [ { id: "example.com.", name: "example.com.", kind: "Native" } ].to_json)

    delete zone_rrset_path("example.com.", "rrset", name: "www.example.com.", type: "A")
    follow_redirect!
    assert_response :success
    assert_not_includes response.body, "Yes, Delete PTR Record"
  end

  test "viewer is blocked from deleting or dismissing pending PTR deletions" do
    sign_in_as(@viewer)

    post delete_ptr_records_zone_path("example.com."), params: { reverse_zone: "2.0.192.in-addr.arpa." }
    assert_redirected_to root_path

    post dismiss_ptr_delete_prompt_zone_path("example.com."), params: { reverse_zone: "2.0.192.in-addr.arpa." }
    assert_redirected_to root_path
  end
end
