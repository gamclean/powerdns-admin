require "test_helper"

class Powerdns::RecordValidatorTest < ActiveSupport::TestCase
  test "validates A and AAAA records" do
    assert Powerdns::RecordValidator.validate_rrset(
      name: "www.example.com.", type: "A", ttl: 3600, changetype: "REPLACE",
      records: [ { content: "192.0.2.1", disabled: false } ]
    )[:valid]

    invalid_a = Powerdns::RecordValidator.validate_rrset(
      name: "www.example.com.", type: "A", ttl: 3600, changetype: "REPLACE",
      records: [ { content: "999.0.2.1", disabled: false } ]
    )
    assert_not invalid_a[:valid]

    assert Powerdns::RecordValidator.validate_rrset(
      name: "www.example.com.", type: "AAAA", ttl: 3600, changetype: "REPLACE",
      records: [ { content: "2001:db8::1", disabled: false } ]
    )[:valid]

    invalid_aaaa = Powerdns::RecordValidator.validate_rrset(
      name: "www.example.com.", type: "AAAA", ttl: 3600, changetype: "REPLACE",
      records: [ { content: "192.0.2.1", disabled: false } ]
    )
    assert_not invalid_aaaa[:valid]
  end

  test "validates CNAME, MX, SRV, TXT, and TTL" do
    assert Powerdns::RecordValidator.validate_rrset(
      name: "blog.example.com.", type: "CNAME", ttl: 300, changetype: "REPLACE",
      records: [ { content: "example.com.", disabled: false } ]
    )[:valid]

    assert_not Powerdns::RecordValidator.validate_rrset(
      name: "blog.example.com.", type: "CNAME", ttl: 300, changetype: "REPLACE",
      records: [ { content: "example.com", disabled: false } ]
    )[:valid]

    assert Powerdns::RecordValidator.validate_rrset(
      name: "example.com.", type: "MX", ttl: 3600, changetype: "REPLACE",
      records: [ { content: "10 mail.example.com.", disabled: false } ]
    )[:valid]

    assert Powerdns::RecordValidator.validate_rrset(
      name: "_sip._tcp.example.com.", type: "SRV", ttl: 3600, changetype: "REPLACE",
      records: [ { content: "10 5 5060 sip.example.com.", disabled: false } ]
    )[:valid]

    assert Powerdns::RecordValidator.validate_rrset(
      name: "example.com.", type: "TXT", ttl: 3600, changetype: "REPLACE",
      records: [ { content: '"v=spf1 mx -all"', disabled: false } ]
    )[:valid]

    assert_not Powerdns::RecordValidator.validate_rrset(
      name: "example.com.", type: "A", ttl: 0, changetype: "REPLACE",
      records: [ { content: "192.0.2.1", disabled: false } ]
    )[:valid]
  end

  test "validate_rrset! raises Powerdns::ValidationError on failure" do
    assert_raises(Powerdns::ValidationError) do
      Powerdns::RecordValidator.validate_rrset!(
        name: "www.example.com.", type: "A", ttl: 3600, changetype: "REPLACE",
        records: [ { content: "not-an-ip", disabled: false } ]
      )
    end
  end
end
