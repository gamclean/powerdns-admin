require "ipaddr"

module Powerdns
  class PtrSync
    Result = Struct.new(:created, :missing_zones, keyword_init: true)

    def self.ptr_fqdn_for(ip_str)
      ip = IPAddr.new(ip_str.to_s.strip)
      "#{ip.reverse}."
    end

    def self.suggested_reverse_zone_for(ip_str)
      ip = IPAddr.new(ip_str.to_s.strip)
      fqdn = "#{ip.reverse}."
      labels = fqdn.chomp(".").split(".")

      if ip.ipv4?
        # Standard /24 reverse zone: drop the host octet (first label)
        "#{labels[1..].join('.')}."
      else
        # Standard /64 reverse zone: drop the 16 interface-ID nibbles
        "#{labels[16..].join('.')}."
      end
    end

    def initialize(mutator:)
      @mutator = mutator
      @client = mutator.client
    end

    # Syncs PTR records for an A or AAAA RRset.
    # Automatically adds PTRs when a matching reverse zone exists;
    # returns missing reverse zones so the UI can ask the user to create them.
    def sync(forward_fqdn:, record_type:, ttl:, records:)
      type = record_type.to_s.upcase
      return Result.new(created: [], missing_zones: []) unless %w[A AAAA].include?(type)

      active_ips = Array(records).reject { |r| r["disabled"] }.map { |r| r["content"].to_s.strip }.reject(&:blank?)
      return Result.new(created: [], missing_zones: []) if active_ips.empty?

      existing_zones = Array(@client.list_zones).map { |z| RecordNormalizer.normalize_zone_name(z["name"]) }

      created = []
      missing_by_zone = {}

      active_ips.each do |ip_str|
        ptr_fqdn = self.class.ptr_fqdn_for(ip_str)
        matching_zone = find_longest_matching_zone(ptr_fqdn, existing_zones)

        if matching_zone
          @mutator.patch_rrsets(matching_zone, [
            {
              "name" => ptr_fqdn,
              "type" => "PTR",
              "ttl" => ttl.to_i,
              "changetype" => "REPLACE",
              "records" => [ { "content" => forward_fqdn, "disabled" => false } ]
            }
          ])
          created << { reverse_zone: matching_zone, ptr_name: ptr_fqdn, target: forward_fqdn, ip: ip_str }
        else
          suggested_zone = self.class.suggested_reverse_zone_for(ip_str)
          missing_by_zone[suggested_zone] ||= {
            "reverse_zone" => suggested_zone,
            "ptrs" => []
          }
          missing_by_zone[suggested_zone]["ptrs"] << {
            "ptr_name" => ptr_fqdn,
            "target" => forward_fqdn,
            "ttl" => ttl.to_i,
            "ip" => ip_str
          }
        end
      end

      Result.new(created: created, missing_zones: missing_by_zone.values)
    end

    def create_reverse_zone_and_ptrs(reverse_zone:, ptrs:)
      zone_name = RecordNormalizer.normalize_zone_name(reverse_zone)
      existing_zones = Array(@client.list_zones).map { |z| RecordNormalizer.normalize_zone_name(z["name"]) }

      unless existing_zones.include?(zone_name)
        @mutator.create_zone({
          "name" => zone_name,
          "kind" => "Native",
          "soa_edit_api" => @mutator.server.default_soa_edit_api,
          "nameservers" => @mutator.server.default_nameservers_list
        })
      end

      rrsets = Array(ptrs).map do |ptr|
        p = ptr.deep_stringify_keys
        {
          "name" => p["ptr_name"],
          "type" => "PTR",
          "ttl" => p["ttl"].to_i,
          "changetype" => "REPLACE",
          "records" => [ { "content" => p["target"], "disabled" => false } ]
        }
      end

      @mutator.patch_rrsets(zone_name, rrsets) if rrsets.any?
      zone_name
    end

    private

    def find_longest_matching_zone(ptr_fqdn, existing_zones)
      existing_zones
        .select { |z| ptr_fqdn == z || ptr_fqdn.end_with?(".#{z}") }
        .max_by(&:length)
    end
  end
end
