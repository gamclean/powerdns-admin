class AppSetting < ApplicationRecord
  VALUE_TYPES = %w[string integer boolean json].freeze

  DEFAULTS = {
    "default_ttl" => { value: "3600", value_type: "integer" },
    "audit_log_retention_days" => { value: "90", value_type: "integer" },
    "allowed_record_types" => { value: %w[A AAAA CNAME MX TXT SRV NS PTR CAA].to_json, value_type: "json" }
  }.freeze

  validates :key, presence: true, uniqueness: true
  validates :value_type, presence: true, inclusion: { in: VALUE_TYPES }

  def self.get(key, default: nil)
    setting = find_by(key: key.to_s)
    if setting
      setting.typed_value
    elsif DEFAULTS.key?(key.to_s)
      cast_value(DEFAULTS[key.to_s][:value], DEFAULTS[key.to_s][:value_type])
    else
      default
    end
  end

  def self.set(key, raw_value, value_type: nil)
    key_str = key.to_s
    inferred_type = value_type || DEFAULTS.dig(key_str, :value_type) || "string"
    serialized = case inferred_type
    when "json"
      raw_value.is_a?(String) ? raw_value : raw_value.to_json
    when "boolean"
      ActiveModel::Type::Boolean.new.cast(raw_value).to_s
    else
      raw_value.to_s
    end

    setting = find_or_initialize_by(key: key_str)
    setting.value_type = inferred_type
    setting.value = serialized
    setting.save!
    setting
  end

  def self.default_ttl
    get("default_ttl", default: 3600).to_i
  end

  def self.audit_log_retention_days
    get("audit_log_retention_days", default: 90).to_i
  end

  def self.allowed_record_types
    Array(get("allowed_record_types", default: RecordTemplateItem::SUPPORTED_TYPES))
  end

  def self.cast_value(raw, type)
    case type
    when "integer"
      raw.to_i
    when "boolean"
      ActiveModel::Type::Boolean.new.cast(raw)
    when "json"
      raw.present? ? JSON.parse(raw) : nil
    else
      raw.to_s
    end
  rescue JSON::ParserError
    raw
  end

  def typed_value
    self.class.cast_value(value, value_type)
  end
end
