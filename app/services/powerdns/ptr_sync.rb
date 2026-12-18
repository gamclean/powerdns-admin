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

    # Finds existing PTR records in reverse zones that match the given A/AAAA RRset's IPs and forward FQDN.
    # Returns an array of hashes grouped by reverse_zone so the UI can ask whether to delete them.
    def find_existing_ptrs(forward_fqdn:, record_type:, records:)
      type = record_type.to_s.upcase
      return [] unless %w[A AAAA].include?(type)

      ips = Array(records).map { |r| r["content"].to_s.strip }.reject(&:blank?).uniq
      return [] if ips.empty?

      normalized_target = RecordNormalizer.normalize_zone_name(forward_fqdn)
      existing_zones = Array(@client.list_zones).map { |z| RecordNormalizer.normalize_zone_name(z["name"]) }
      fetched_zones = {}
      matches_by_zone = {}

      ips.each do |ip_str|
        ptr_fqdn = safe_ptr_fqdn_for(ip_str)
        next if ptr_fqdn.nil?

        matching_zone = find_longest_matching_zone(ptr_fqdn, existing_zones)
        next unless matching_zone

        zone_data = fetched_zones[matching_zone] ||= safe_get_zone(matching_zone)
        next unless zone_data

        ptr_rrset = find_ptr_rrset(zone_data, ptr_fqdn)
        next unless ptr_rrset

        target_matches = Array(ptr_rrset["records"]).any? do |rec|
          RecordNormalizer.normalize_zone_name(rec["content"]) == normalized_target
        end
        next unless target_matches

        matches_by_zone[matching_zone] ||= {
          "reverse_zone" => matching_zone,
          "ptrs" => []
        }
        matches_by_zone[matching_zone]["ptrs"] << {
          "ptr_name" => ptr_fqdn,
          "target" => normalized_target,
          "ip" => ip_str,
          "ttl" => ptr_rrset["ttl"].to_i
        }
      end

      matches_by_zone.values
    end

    # Deletes matching PTR records from a reverse zone.
    # If a PTR RRset has other targets besides the deleted hostname(s), preserves those remaining targets.
    def delete_ptrs(reverse_zone:, ptrs:)
      zone_name = RecordNormalizer.normalize_zone_name(reverse_zone)
      zone_data = safe_get_zone(zone_name)
      return 0 unless zone_data

      targets_by_ptr = Hash.new { |h, k| h[k] = [] }
      Array(ptrs).each do |ptr|
        p = ptr.deep_stringify_keys
        ptr_name = RecordNormalizer.normalize_zone_name(p["ptr_name"])
        target = RecordNormalizer.normalize_zone_name(p["target"])
        next if ptr_name.empty? || target.empty?

        targets_by_ptr[ptr_name] << target
      end

      rrsets_to_patch = []
      deleted_count = 0

      targets_by_ptr.each do |ptr_name, targets_to_remove|
        existing_rrset = find_ptr_rrset(zone_data, ptr_name)
        next unless existing_rrset

        remove_set = targets_to_remove.to_set
        existing_records = Array(existing_rrset["records"])
        remaining_records = existing_records.reject do |rec|
          remove_set.include?(RecordNormalizer.normalize_zone_name(rec["content"]))
        end

        removed = existing_records.size - remaining_records.size
        next if removed <= 0

        deleted_count += removed

        if remaining_records.empty?
          rrsets_to_patch << {
            "name" => ptr_name,
            "type" => "PTR",
            "changetype" => "DELETE"
          }
        else
          patch = {
            "name" => ptr_name,
            "type" => "PTR",
            "ttl" => existing_rrset["ttl"].to_i,
            "changetype" => "REPLACE",
            "records" => remaining_records
          }
          patch["comments"] = existing_rrset["comments"] if existing_rrset["comments"].present?
          rrsets_to_patch << patch
        end
      end

      @mutator.patch_rrsets(zone_name, rrsets_to_patch) if rrsets_to_patch.any?
      deleted_count
    end

    private

    def safe_ptr_fqdn_for(ip_str)
      self.class.ptr_fqdn_for(ip_str)
    rescue IPAddr::InvalidAddressError
      nil
    end

    def safe_get_zone(zone_name)
      @client.get_zone(zone_name)
    rescue Powerdns::NotFoundError
      nil
    end

    def find_ptr_rrset(zone_data, ptr_fqdn)
      Array(zone_data["rrsets"]).find do |rrset|
        rrset["type"].to_s.upcase == "PTR" &&
          RecordNormalizer.normalize_zone_name(rrset["name"]) == ptr_fqdn
      end
    end

    def find_longest_matching_zone(ptr_fqdn, existing_zones)
      existing_zones
        .select { |z| ptr_fqdn == z || ptr_fqdn.end_with?(".#{z}") }
        .max_by(&:length)
    end
  end
end
