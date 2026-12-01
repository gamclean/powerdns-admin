require "ipaddr"

module Powerdns
  class RecordValidator
    FQDN_REGEX = /\A(?:\*\.)?(?:[a-z0-9_](?:[a-z0-9_-]{0,61}[a-z0-9_])?\.)+\z/i
    RECORD_NAME_REGEX = /\A(?:\*\.)?(?:[a-z0-9_](?:[a-z0-9_-]{0,61}[a-z0-9_])?\.)+\z/i

    def self.validate_rrset(rrset)
      new(rrset).validate
    end

    def self.validate_rrset!(rrset)
      result = validate_rrset(rrset)
      raise Powerdns::ValidationError, result[:errors] unless result[:valid]
      result
    end

    def initialize(rrset)
      @rrset = rrset.deep_stringify_keys
      @errors = []
    end

    def validate
      name = @rrset["name"].to_s
      type = @rrset["type"].to_s.upcase
      changetype = @rrset["changetype"].to_s.upcase.presence || "REPLACE"

      if name.blank? || !name.end_with?(".") || !name.match?(RECORD_NAME_REGEX)
        @errors << "Record name '#{name}' must be a valid FQDN ending with a dot"
      end

      if type.blank?
        @errors << "Record type is required"
      end

      unless %w[REPLACE DELETE].include?(changetype)
        @errors << "Invalid changetype '#{changetype}'"
      end

      if changetype == "REPLACE"
        ttl = @rrset["ttl"]
        if ttl.nil? || !ttl.to_s.match?(/\A\d+\z/) || ttl.to_i <= 0
          @errors << "TTL must be a positive integer"
        end

        records = Array(@rrset["records"])
        if records.empty?
          @errors << "At least one record value is required"
        else
          records.each do |rec|
            content = rec.deep_stringify_keys["content"].to_s
            validate_content(type, content)
          end
        end
      end

      { valid: @errors.empty?, errors: @errors }
    end

    private

    def validate_content(type, content)
      if content.blank?
        @errors << "#{type} record content cannot be blank"
        return
      end

      case type
      when "A"
        validate_ipv4(content)
      when "AAAA"
        validate_ipv6(content)
      when "CNAME", "NS", "PTR"
        validate_fqdn(type, content)
      when "MX"
        validate_mx(content)
      when "SRV"
        validate_srv(content)
      when "TXT"
        validate_txt(content)
      when "CAA"
        validate_caa(content)
      end
    end

    def validate_ipv4(content)
      ip = IPAddr.new(content)
      @errors << "A record '#{content}' must be a valid IPv4 address" unless ip.ipv4?
    rescue IPAddr::InvalidAddressError
      @errors << "A record '#{content}' must be a valid IPv4 address"
    end

    def validate_ipv6(content)
      ip = IPAddr.new(content)
      @errors << "AAAA record '#{content}' must be a valid IPv6 address" unless ip.ipv6?
    rescue IPAddr::InvalidAddressError
      @errors << "AAAA record '#{content}' must be a valid IPv6 address"
    end

    def validate_fqdn(type, content)
      unless content.end_with?(".") && content.match?(FQDN_REGEX)
        @errors << "#{type} record '#{content}' must be a valid FQDN ending with a dot"
      end
    end

    def validate_mx(content)
      parts = content.split(/\s+/)
      if parts.length != 2
        @errors << "MX record '#{content}' must have format '<priority> <target>'"
        return
      end

      priority, target = parts
      unless valid_uint16?(priority)
        @errors << "MX priority '#{priority}' must be an integer between 0 and 65535"
      end

      unless target == "." || (target.end_with?(".") && target.match?(FQDN_REGEX))
        @errors << "MX target '#{target}' must be a valid FQDN ending with a dot"
      end
    end

    def validate_srv(content)
      parts = content.split(/\s+/)
      if parts.length != 4
        @errors << "SRV record '#{content}' must have format '<priority> <weight> <port> <target>'"
        return
      end

      priority, weight, port, target = parts
      @errors << "SRV priority '#{priority}' must be 0..65535" unless valid_uint16?(priority)
      @errors << "SRV weight '#{weight}' must be 0..65535" unless valid_uint16?(weight)
      @errors << "SRV port '#{port}' must be 0..65535" unless valid_uint16?(port)
      unless target == "." || (target.end_with?(".") && target.match?(FQDN_REGEX))
        @errors << "SRV target '#{target}' must be a valid FQDN ending with a dot (or '.')"
      end
    end

    def validate_txt(content)
      unless RecordNormalizer.properly_quoted_txt?(content)
        @errors << "TXT record must be enclosed in double quotes"
      end
    end

    def validate_caa(content)
      unless content.match?(/\A\d+\s+[a-z0-9]+\s+".*"\z/i)
        @errors << "CAA record '#{content}' must have format '<flag> <tag> \"<value>\"'"
      end
    end

    def valid_uint16?(str)
      str.match?(/\A\d+\z/) && str.to_i.between?(0, 65_535)
    end
  end
end
