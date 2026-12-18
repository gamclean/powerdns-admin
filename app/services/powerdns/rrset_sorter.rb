require "ipaddr"

module Powerdns
  class RrsetSorter
    DEFAULT_COLUMN = "name".freeze
    DEFAULT_DIRECTION = "asc".freeze

    SORT_COLUMNS = %w[name type ttl records status comments].freeze
    SORT_DIRECTIONS = %w[asc desc].freeze

    SORT_OPTIONS = [
      [ "Sort: Name", "name" ],
      [ "Sort: Type", "type" ],
      [ "Sort: TTL", "ttl" ],
      [ "Sort: Records", "records" ],
      [ "Sort: Status", "status" ],
      [ "Sort: Comments", "comments" ]
    ].freeze

    def self.normalize_column(column)
      value = column.to_s.strip.downcase
      SORT_COLUMNS.include?(value) ? value : DEFAULT_COLUMN
    end

    def self.normalize_direction(direction)
      value = direction.to_s.strip.downcase
      SORT_DIRECTIONS.include?(value) ? value : DEFAULT_DIRECTION
    end

    def self.call(rrsets, zone_name:, column: DEFAULT_COLUMN, direction: DEFAULT_DIRECTION)
      new(rrsets, zone_name: zone_name, column: column, direction: direction).call
    end

    def initialize(rrsets, zone_name:, column: DEFAULT_COLUMN, direction: DEFAULT_DIRECTION)
      @rrsets = Array(rrsets)
      @zone_name = zone_name.to_s
      @column = self.class.normalize_column(column)
      @direction = self.class.normalize_direction(direction)
    end

    def call
      keyed = @rrsets.map do |rrset|
        relative = Powerdns::RecordNormalizer.relative_name(rrset["name"], @zone_name)
        tiebreaker = tiebreaker_key(rrset, relative)
        primary = primary_key(rrset, relative)
        [ primary, tiebreaker, rrset ]
      end

      keyed.sort! do |(pa, ta, _), (pb, tb, _)|
        cmp = compare_primary(pa, pb)
        cmp.zero? ? (ta <=> tb) : cmp
      end

      keyed.map(&:last)
    end

    private

    def compare_primary(pa, pb)
      if @column == "comments"
        # Keep RRsets without comments at the end regardless of sort direction.
        blank_cmp = pa[0] <=> pb[0]
        return blank_cmp unless blank_cmp.zero?

        cmp = pa[1] <=> pb[1]
        @direction == "desc" ? -cmp : cmp
      else
        cmp = pa <=> pb
        @direction == "desc" ? -cmp : cmp
      end
    end

    def primary_key(rrset, relative)
      case @column
      when "name"
        [ apex_rank(relative), natural_sort_key(relative), rrset["name"].to_s.downcase ]
      when "type"
        rrset["type"].to_s.upcase
      when "ttl"
        rrset["ttl"].to_i
      when "records"
        records_sort_key(rrset)
      when "status"
        status_rank(rrset)
      when "comments"
        text = comments_text(rrset)
        [ text.empty? ? 1 : 0, natural_sort_key(text) ]
      end
    end

    def tiebreaker_key(rrset, relative)
      [ apex_rank(relative), natural_sort_key(relative), rrset["name"].to_s.downcase, rrset["type"].to_s.upcase ]
    end

    def apex_rank(relative)
      relative == "@" ? 0 : 1
    end

    def status_rank(rrset)
      records = Array(rrset["records"])
      return 0 if records.empty?

      disabled_count = records.count { |r| r["disabled"] }
      if disabled_count == records.size
        2 # Disabled
      elsif disabled_count > 0
        1 # Partial
      else
        0 # Active
      end
    end

    def records_sort_key(rrset)
      keys = Array(rrset["records"]).map { |r| record_content_sort_key(r["content"]) }.sort
      keys.empty? ? [ [ 2, 0, 0, "" ] ] : keys
    end

    def record_content_sort_key(content)
      value = content.to_s.strip
      if (ip = parse_ip(value))
        [ 0, ip.ipv4? ? 4 : 6, ip.to_i, "" ]
      else
        [ 1, 0, 0, natural_sort_key(value) ]
      end
    end

    def parse_ip(value)
      return nil if value.empty? || value.include?("/")

      IPAddr.new(value)
    rescue IPAddr::InvalidAddressError
      nil
    end

    def comments_text(rrset)
      Array(rrset["comments"]).map { |c| c["content"].to_s.strip }.reject(&:empty?).join(" ")
    end

    def natural_sort_key(value)
      value.to_s.downcase.gsub(/\d+/) { |digits| digits.rjust(20, "0") }
    end
  end
end
