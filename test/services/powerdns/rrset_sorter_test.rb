require "test_helper"

class Powerdns::RrsetSorterTest < ActiveSupport::TestCase
  setup do
    @zone_name = "example.com."
    @rrsets = [
      {
        "name" => "web10.example.com.",
        "type" => "A",
        "ttl" => 300,
        "records" => [ { "content" => "192.0.2.10", "disabled" => false } ],
        "comments" => [ { "content" => "Zeta node" } ]
      },
      {
        "name" => "web2.example.com.",
        "type" => "A",
        "ttl" => 3600,
        "records" => [ { "content" => "192.0.2.2", "disabled" => true } ],
        "comments" => []
      },
      {
        "name" => "example.com.",
        "type" => "SOA",
        "ttl" => 86400,
        "records" => [ { "content" => "ns1.example.com. hostmaster.example.com. 1 3600 600 86400 300", "disabled" => false } ],
        "comments" => []
      },
      {
        "name" => "mail.example.com.",
        "type" => "MX",
        "ttl" => 600,
        "records" => [
          { "content" => "10 mail2.example.com.", "disabled" => false },
          { "content" => "5 mail1.example.com.", "disabled" => true }
        ],
        "comments" => [ { "content" => "Alpha mail" } ]
      },
      {
        "name" => "ipv6.example.com.",
        "type" => "AAAA",
        "ttl" => 300,
        "records" => [ { "content" => "2001:db8::2", "disabled" => false } ],
        "comments" => []
      },
      {
        "name" => "ipv6-high.example.com.",
        "type" => "AAAA",
        "ttl" => 300,
        "records" => [ { "content" => "2001:db8::10", "disabled" => false } ],
        "comments" => []
      }
    ]
  end

  test "normalizes invalid sort column and direction to defaults" do
    assert_equal "name", Powerdns::RrsetSorter.normalize_column("invalid")
    assert_equal "name", Powerdns::RrsetSorter.normalize_column(nil)
    assert_equal "records", Powerdns::RrsetSorter.normalize_column(" RECORDS ")

    assert_equal "asc", Powerdns::RrsetSorter.normalize_direction("sideways")
    assert_equal "asc", Powerdns::RrsetSorter.normalize_direction(nil)
    assert_equal "desc", Powerdns::RrsetSorter.normalize_direction(" DESC ")
  end

  test "sorts by name ascending with apex first and natural numeric ordering" do
    sorted = Powerdns::RrsetSorter.call(@rrsets, zone_name: @zone_name, column: "name", direction: "asc")
    names = sorted.map { |r| r["name"] }

    assert_equal [
      "example.com.",
      "ipv6.example.com.",
      "ipv6-high.example.com.",
      "mail.example.com.",
      "web2.example.com.",
      "web10.example.com."
    ], names
  end

  test "sorts by name descending" do
    sorted = Powerdns::RrsetSorter.call(@rrsets, zone_name: @zone_name, column: "name", direction: "desc")
    names = sorted.map { |r| r["name"] }

    assert_equal [
      "web10.example.com.",
      "web2.example.com.",
      "mail.example.com.",
      "ipv6-high.example.com.",
      "ipv6.example.com.",
      "example.com."
    ], names
  end

  test "sorts by type ascending and descending with deterministic name tiebreaker" do
    asc = Powerdns::RrsetSorter.call(@rrsets, zone_name: @zone_name, column: "type", direction: "asc")
    assert_equal [
      [ "web2.example.com.", "A" ],
      [ "web10.example.com.", "A" ],
      [ "ipv6.example.com.", "AAAA" ],
      [ "ipv6-high.example.com.", "AAAA" ],
      [ "mail.example.com.", "MX" ],
      [ "example.com.", "SOA" ]
    ], asc.map { |r| [ r["name"], r["type"] ] }

    desc = Powerdns::RrsetSorter.call(@rrsets, zone_name: @zone_name, column: "type", direction: "desc")
    assert_equal [
      [ "example.com.", "SOA" ],
      [ "mail.example.com.", "MX" ],
      [ "ipv6.example.com.", "AAAA" ],
      [ "ipv6-high.example.com.", "AAAA" ],
      [ "web2.example.com.", "A" ],
      [ "web10.example.com.", "A" ]
    ], desc.map { |r| [ r["name"], r["type"] ] }
  end

  test "sorts by ttl numerically ascending and descending" do
    asc = Powerdns::RrsetSorter.call(@rrsets, zone_name: @zone_name, column: "ttl", direction: "asc")
    assert_equal [ 300, 300, 300, 600, 3600, 86400 ], asc.map { |r| r["ttl"] }

    desc = Powerdns::RrsetSorter.call(@rrsets, zone_name: @zone_name, column: "ttl", direction: "desc")
    assert_equal [ 86400, 3600, 600, 300, 300, 300 ], desc.map { |r| r["ttl"] }
  end

  test "sorts by records with IPv4, IPv6, and natural text ordering" do
    asc = Powerdns::RrsetSorter.call(@rrsets, zone_name: @zone_name, column: "records", direction: "asc")
    assert_equal [
      "web2.example.com.",      # 192.0.2.2 (IPv4)
      "web10.example.com.",     # 192.0.2.10 (IPv4)
      "ipv6.example.com.",      # 2001:db8::2 (IPv6)
      "ipv6-high.example.com.", # 2001:db8::10 (IPv6)
      "mail.example.com.",      # 5 mail1.example.com. (natural)
      "example.com."            # ns1.example.com. ...
    ], asc.map { |r| r["name"] }

    desc = Powerdns::RrsetSorter.call(@rrsets, zone_name: @zone_name, column: "records", direction: "desc")
    assert_equal [
      "example.com.",
      "mail.example.com.",
      "ipv6-high.example.com.",
      "ipv6.example.com.",
      "web10.example.com.",
      "web2.example.com."
    ], desc.map { |r| r["name"] }
  end

  test "sorts by status ascending (Active, Partial, Disabled) and descending" do
    asc = Powerdns::RrsetSorter.call(@rrsets, zone_name: @zone_name, column: "status", direction: "asc")
    assert_equal "mail.example.com.", asc[-2]["name"] # Partial
    assert_equal "web2.example.com.", asc[-1]["name"] # Disabled

    desc = Powerdns::RrsetSorter.call(@rrsets, zone_name: @zone_name, column: "status", direction: "desc")
    assert_equal "web2.example.com.", desc[0]["name"] # Disabled
    assert_equal "mail.example.com.", desc[1]["name"] # Partial
  end

  test "sorts by comments keeping blank comments at the bottom in both directions" do
    asc = Powerdns::RrsetSorter.call(@rrsets, zone_name: @zone_name, column: "comments", direction: "asc")
    assert_equal [ "mail.example.com.", "web10.example.com." ], asc.first(2).map { |r| r["name"] }

    desc = Powerdns::RrsetSorter.call(@rrsets, zone_name: @zone_name, column: "comments", direction: "desc")
    assert_equal [ "web10.example.com.", "mail.example.com." ], desc.first(2).map { |r| r["name"] }
    # Blank comments remain after commented records
    assert_equal "example.com.", desc[2]["name"]
  end
end
