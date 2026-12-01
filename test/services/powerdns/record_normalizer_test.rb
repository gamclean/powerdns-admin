require "test_helper"

class Powerdns::RecordNormalizerTest < ActiveSupport::TestCase
  test "normalizes zone names with trailing dot" do
    assert_equal "example.com.", Powerdns::RecordNormalizer.normalize_zone_name("Example.COM")
    assert_equal "example.com.", Powerdns::RecordNormalizer.normalize_zone_name("example.com.")
  end

  test "converts relative record names to FQDNs" do
    assert_equal "example.com.", Powerdns::RecordNormalizer.normalize_record_name("@", "example.com.")
    assert_equal "example.com.", Powerdns::RecordNormalizer.normalize_record_name("", "example.com.")
    assert_equal "www.example.com.", Powerdns::RecordNormalizer.normalize_record_name("www", "example.com.")
    assert_equal "a.b.example.com.", Powerdns::RecordNormalizer.normalize_record_name("a.b", "example.com")
    assert_equal "www.example.com.", Powerdns::RecordNormalizer.normalize_record_name("www.example.com", "example.com.")
    assert_equal "www.example.com.", Powerdns::RecordNormalizer.normalize_record_name("www.example.com.", "example.com.")
  end

  test "converts FQDN back to relative display name" do
    assert_equal "@", Powerdns::RecordNormalizer.relative_name("example.com.", "example.com.")
    assert_equal "www", Powerdns::RecordNormalizer.relative_name("www.example.com.", "example.com.")
    assert_equal "sub.api", Powerdns::RecordNormalizer.relative_name("sub.api.example.com.", "example.com.")
  end

  test "ensures trailing dots on CNAME, NS, PTR, MX, SRV" do
    assert_equal "target.example.com.", Powerdns::RecordNormalizer.normalize_content("CNAME", "target.example.com")
    assert_equal "ns1.example.com.", Powerdns::RecordNormalizer.normalize_content("NS", "ns1.example.com")
    assert_equal "host.example.com.", Powerdns::RecordNormalizer.normalize_content("PTR", "host.example.com")
    assert_equal "10 mail.example.com.", Powerdns::RecordNormalizer.normalize_content("MX", "10 mail.example.com")
    assert_equal "10 5 5060 sip.example.com.", Powerdns::RecordNormalizer.normalize_content("SRV", "10 5 5060 sip.example.com")
  end

  test "quotes TXT records properly without double-quoting" do
    assert_equal '"v=spf1 mx -all"', Powerdns::RecordNormalizer.normalize_content("TXT", "v=spf1 mx -all")
    assert_equal '"v=spf1 mx -all"', Powerdns::RecordNormalizer.normalize_content("TXT", '"v=spf1 mx -all"')
    assert_equal '"part1" "part2"', Powerdns::RecordNormalizer.normalize_content("TXT", '"part1" "part2"')
    assert_equal '"hello \\"world\\""', Powerdns::RecordNormalizer.normalize_content("TXT", 'hello "world"')
  end
end
