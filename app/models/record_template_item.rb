class RecordTemplateItem < ApplicationRecord
  SUPPORTED_TYPES = %w[A AAAA CNAME MX TXT SRV NS PTR CAA].freeze

  belongs_to :record_template

  normalizes :name, with: ->(n) { n.strip }
  normalizes :record_type, with: ->(t) { t.strip.upcase }
  normalizes :content, with: ->(c) { c.strip }

  validates :name, presence: true
  validates :record_type, presence: true, inclusion: { in: SUPPORTED_TYPES }
  validates :ttl, presence: true, numericality: { only_integer: true, greater_than: 0 }
  validates :content, presence: true
  validates :priority, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 65_535 }, allow_nil: true

  def render_content(zone_name)
    bare_zone = zone_name.to_s.sub(/\.\z/, "")
    rendered = content.gsub("{{zone}}", bare_zone)
    if %w[MX SRV].include?(record_type) && priority.present? && !rendered.match?(/\A\d+\s+/)
      "#{priority} #{rendered}"
    else
      rendered
    end
  end
end
