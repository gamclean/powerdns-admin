module Powerdns
  class ZoneMutator
    attr_reader :server, :user, :ip_address, :client

    def initialize(pdns_server:, user: nil, ip_address: nil, client: nil)
      @server = pdns_server
      @user = user
      @ip_address = ip_address
      @client = client || Powerdns::Client.new(pdns_server)
    end

    def create_zone(payload, template: nil)
      normalized_payload = payload.deep_stringify_keys
      normalized_payload["name"] = RecordNormalizer.normalize_zone_name(normalized_payload["name"])
      if normalized_payload["nameservers"].is_a?(Array)
        normalized_payload["nameservers"] = normalized_payload["nameservers"].map do |ns|
          RecordNormalizer.ensure_trailing_dot(ns.to_s.strip)
        end.reject(&:blank?)
      end

      created = client.create_zone(normalized_payload)

      AuditLog.transaction do
        write_audit_log(
          action: "zone.create",
          target_type: "Zone",
          target_identifier: normalized_payload["name"],
          before_state: nil,
          after_state: summarize_zone(created || normalized_payload)
        )
      end

      if template.present?
        apply_template(created["id"] || normalized_payload["name"], template)
      end

      created
    end

    def delete_zone(zone_id)
      before_zone = safe_get_zone(zone_id)
      client.delete_zone(zone_id)

      AuditLog.transaction do
        write_audit_log(
          action: "zone.delete",
          target_type: "Zone",
          target_identifier: before_zone&.dig("name") || zone_id.to_s,
          before_state: summarize_zone(before_zone),
          after_state: nil
        )
      end

      true
    end

    def update_zone_settings(zone_id, payload)
      before_zone = safe_get_zone(zone_id)
      client.update_zone(zone_id, payload)
      after_zone = safe_get_zone(zone_id)

      AuditLog.transaction do
        write_audit_log(
          action: "zone.update",
          target_type: "Zone",
          target_identifier: after_zone&.dig("name") || before_zone&.dig("name") || zone_id.to_s,
          before_state: summarize_zone_settings(before_zone),
          after_state: summarize_zone_settings(after_zone || payload)
        )
      end

      after_zone
    end

    def patch_rrsets(zone_id, rrsets_array)
      zone_name = RecordNormalizer.normalize_zone_name(zone_id)
      normalized = Array(rrsets_array).map { |r| RecordNormalizer.normalize_rrset(r, zone_name) }
      normalized.each { |r| RecordValidator.validate_rrset!(r) }

      before_zone = safe_get_zone(zone_id)
      affected_keys = normalized.map { |r| [ r["name"], r["type"] ] }
      before_rrsets = extract_rrsets(before_zone, affected_keys)

      client.patch_rrsets(zone_id, normalized)

      after_zone = safe_get_zone(zone_id)
      after_rrsets = extract_rrsets(after_zone, affected_keys)

      action = normalized.all? { |r| r["changetype"] == "DELETE" } ? "rrset.delete" : "rrset.update"
      identifier = if normalized.length == 1
        "#{normalized.first['name']} [#{normalized.first['type']}]"
      else
        "#{zone_name} (#{normalized.length} RRsets)"
      end

      AuditLog.transaction do
        write_audit_log(
          action: action,
          target_type: "RRset",
          target_identifier: identifier,
          before_state: before_rrsets,
          after_state: after_rrsets
        )
      end

      after_zone
    end

    def apply_template(zone_id, record_template)
      before_zone = client.get_zone(zone_id)
      diff = TemplateDiff.new(zone: before_zone, template: record_template)
      return before_zone unless diff.any_changes?

      payload = diff.rrsets_payload
      payload.each { |r| RecordValidator.validate_rrset!(r) }

      affected_keys = payload.map { |r| [ r["name"], r["type"] ] }
      before_rrsets = extract_rrsets(before_zone, affected_keys)

      client.patch_rrsets(zone_id, payload)
      after_zone = safe_get_zone(zone_id)
      after_rrsets = extract_rrsets(after_zone, affected_keys)

      AuditLog.transaction do
        write_audit_log(
          action: "template.apply",
          target_type: "Zone",
          target_identifier: "#{before_zone['name']} (template: #{record_template.name})",
          before_state: before_rrsets,
          after_state: after_rrsets
        )
      end

      after_zone
    end

    def notify_zone(zone_id)
      result = client.notify_zone(zone_id)
      write_audit_log(
        action: "zone.notify",
        target_type: "Zone",
        target_identifier: zone_id.to_s,
        before_state: nil,
        after_state: result
      )
      result
    end

    def axfr_retrieve(zone_id)
      result = client.axfr_retrieve(zone_id)
      write_audit_log(
        action: "zone.axfr_retrieve",
        target_type: "Zone",
        target_identifier: zone_id.to_s,
        before_state: nil,
        after_state: result
      )
      result
    end

    def rectify_zone(zone_id)
      result = client.rectify_zone(zone_id)
      write_audit_log(
        action: "zone.rectify",
        target_type: "Zone",
        target_identifier: zone_id.to_s,
        before_state: nil,
        after_state: result
      )
      result
    end

    def flush_cache(domain)
      result = client.flush_cache(domain)
      write_audit_log(
        action: "cache.flush",
        target_type: "PdnsServer",
        target_identifier: "#{server.name} (#{RecordNormalizer.normalize_zone_name(domain)})",
        before_state: nil,
        after_state: result
      )
      result
    end

    private

    def safe_get_zone(zone_id)
      client.get_zone(zone_id)
    rescue Powerdns::NotFoundError
      nil
    end

    def extract_rrsets(zone, keys)
      return [] unless zone.is_a?(Hash)
      key_set = keys.to_set
      Array(zone["rrsets"]).select { |r| key_set.include?([ r["name"], r["type"] ]) }
    end

    def summarize_zone(zone)
      return nil unless zone.is_a?(Hash)
      zone.slice("id", "name", "kind", "serial", "dnssec", "soa_edit_api", "masters", "account")
    end

    def summarize_zone_settings(zone)
      return nil unless zone.is_a?(Hash)
      zone.slice("kind", "masters", "soa_edit_api", "dnssec", "account", "nsec3param")
    end

    def write_audit_log(action:, target_type:, target_identifier:, before_state:, after_state:)
      AuditLog.create!(
        user: user,
        pdns_server: server,
        action: action,
        target_type: target_type,
        target_identifier: target_identifier,
        before_state: before_state,
        after_state: after_state,
        ip_address: ip_address
      )
    end
  end
end
