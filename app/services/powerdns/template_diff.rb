module Powerdns
  class TemplateDiff
    Entry = Struct.new(:action, :name, :type, :ttl, :before_records, :after_records, :rrset, keyword_init: true)

    def initialize(zone:, template:)
      @zone = zone.deep_stringify_keys
      @template = template
    end

    def entries
      @entries ||= build_entries
    end

    def rrsets_payload
      entries.reject { |e| e.action == :unchanged }.map(&:rrset)
    end

    def any_changes?
      rrsets_payload.any?
    end

    private

    def build_entries
      zone_name = @zone["name"]
      existing_by_key = Array(@zone["rrsets"]).index_by { |r| [ r["name"], r["type"] ] }

      grouped = @template.record_template_items.group_by do |item|
        [ RecordNormalizer.normalize_record_name(item.name, zone_name), item.record_type.upcase ]
      end

      grouped.map do |(fqdn, type), items|
        ttl = items.first.ttl
        records = items.map do |item|
          rendered = item.render_content(zone_name)
          {
            "content" => RecordNormalizer.normalize_content(type, rendered),
            "disabled" => item.disabled
          }
        end

        rrset = RecordNormalizer.normalize_rrset({
          "name" => fqdn,
          "type" => type,
          "ttl" => ttl,
          "changetype" => "REPLACE",
          "records" => records
        }, zone_name)

        existing = existing_by_key[[ fqdn, type ]]
        before_records = existing ? Array(existing["records"]).map { |r| { "content" => r["content"], "disabled" => !!r["disabled"] } } : []
        after_records = rrset["records"]

        action = if existing.nil?
          :add
        elsif existing["ttl"].to_i == rrset["ttl"].to_i && before_records.sort_by { |r| r["content"] } == after_records.sort_by { |r| r["content"] }
          :unchanged
        else
          :update
        end

        Entry.new(
          action: action,
          name: fqdn,
          type: type,
          ttl: rrset["ttl"],
          before_records: before_records,
          after_records: after_records,
          rrset: rrset
        )
      end
    end
  end
end
