module Powerdns
  class RecordNormalizer
    TRAILING_DOT_TYPES = %w[CNAME NS PTR].freeze

    def self.normalize_zone_name(name)
      cleaned = name.to_s.strip.downcase
      return "" if cleaned.empty?
      cleaned.end_with?(".") ? cleaned : "#{cleaned}."
    end

    def self.normalize_record_name(input, zone_name)
      zone = normalize_zone_name(zone_name)
      raw = input.to_s.strip.downcase

      return zone if raw.empty? || raw == "@"
      return raw if raw.end_with?(".")
      return zone if raw == zone.chomp(".")
      return "#{raw}." if raw.end_with?(".#{zone.chomp('.')}")

      "#{raw}.#{zone}"
    end

    def self.relative_name(fqdn, zone_name)
      zone = normalize_zone_name(zone_name)
      name = normalize_zone_name(fqdn)
      return "@" if name == zone

      suffix = ".#{zone}"
      name.end_with?(suffix) ? name.delete_suffix(suffix) : name
    end

    def self.normalize_content(record_type, content)
      type = record_type.to_s.strip.upcase
      value = content.to_s.strip

      case type
      when *TRAILING_DOT_TYPES
        ensure_trailing_dot(value)
      when "MX"
        normalize_mx(value)
      when "SRV"
        normalize_srv(value)
      when "TXT"
        normalize_txt(value)
      else
        value
      end
    end

    def self.normalize_rrset(rrset, zone_name)
      h = rrset.deep_stringify_keys
      type = h["type"].to_s.strip.upcase
      changetype = h["changetype"].to_s.strip.upcase.presence || "REPLACE"

      normalized = {
        "name" => normalize_record_name(h["name"], zone_name),
        "type" => type,
        "changetype" => changetype
      }

      if changetype == "REPLACE"
        normalized["ttl"] = h["ttl"].to_i if h.key?("ttl")
        normalized["records"] = Array(h["records"]).map do |rec|
          r = rec.deep_stringify_keys
          {
            "content" => normalize_content(type, r["content"]),
            "disabled" => ActiveModel::Type::Boolean.new.cast(r["disabled"]) || false
          }
        end
        if h.key?("comments")
          normalized["comments"] = Array(h["comments"]).map do |c|
            ch = c.deep_stringify_keys
            {
              "content" => ch["content"].to_s,
              "account" => ch["account"].to_s,
              "modified_at" => ch["modified_at"]
            }.compact
          end
        end
      end

      normalized
    end

    def self.ensure_trailing_dot(value)
      return value if value.empty? || value == "."
      value.end_with?(".") ? value : "#{value}."
    end

    def self.normalize_mx(value)
      parts = value.split(/\s+/, 2)
      return value if parts.length < 2
      "#{parts[0]} #{ensure_trailing_dot(parts[1].strip)}"
    end

    def self.normalize_srv(value)
      parts = value.split(/\s+/, 4)
      return value if parts.length < 4
      "#{parts[0]} #{parts[1]} #{parts[2]} #{ensure_trailing_dot(parts[3].strip)}"
    end

    def self.normalize_txt(value)
      return '""' if value.empty?
      return value if properly_quoted_txt?(value)

      escaped = value.gsub("\\", "\\\\").gsub('"', '\\"')
      if escaped.bytesize <= 255
        %("#{escaped}")
      else
        escaped.scan(/.{1,255}/m).map { |chunk| %("#{chunk}") }.join(" ")
      end
    end

    def self.properly_quoted_txt?(value)
      # Matches one or more double-quoted strings separated by whitespace: "foo" or "part1" "part2"
      value.match?(/\A"(?:[^"\\]|\\.)*"(?:\s+"(?:[^"\\]|\\.)*")*\z/m)
    end
  end
end
