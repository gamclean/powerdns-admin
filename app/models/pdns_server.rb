class PdnsServer < ApplicationRecord
  SOA_EDIT_API_OPTIONS = %w[DEFAULT INCREASE EPOCH OFF SOA-EDIT SOA-EDIT-INCREASE].freeze

  encrypts :api_key

  has_many :audit_logs, dependent: :nullify

  normalizes :base_url, with: ->(url) { url.strip.sub(%r{/+\z}, "") }
  normalizes :server_id, with: ->(id) { id.strip.presence || "localhost" }
  normalizes :name, with: ->(n) { n.strip }

  validates :name, presence: true, uniqueness: true
  validates :base_url, presence: true, format: { with: /\Ahttps?:\/\/.+\z/i, message: "must start with http:// or https://" }
  validates :server_id, presence: true
  validates :api_key, presence: true
  validates :default_soa_edit_api, inclusion: { in: SOA_EDIT_API_OPTIONS }

  before_save :ensure_single_default, if: :is_default?

  scope :ordered, -> { order(is_default: :desc, name: :asc) }

  def self.default_server
    find_by(is_default: true) || ordered.first
  end

  def default_nameservers_list
    Array(default_nameservers).map { |ns| ns.to_s.strip }.reject(&:blank?)
  end

  def default_nameservers_text
    default_nameservers_list.join("\n")
  end

  def default_nameservers_text=(text)
    self.default_nameservers = text.to_s.split(/[\r\n,]+/).map(&:strip).reject(&:blank?).map do |ns|
      ns.end_with?(".") ? ns : "#{ns}."
    end.uniq
  end

  def client
    Powerdns::Client.new(self)
  end

  def healthy?
    last_health_status == "ok"
  end

  private

  def ensure_single_default
    self.class.where.not(id: id).where(is_default: true).update_all(is_default: false)
  end
end
