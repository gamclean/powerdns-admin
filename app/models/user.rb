class User < ApplicationRecord
  has_secure_password
  has_many :sessions, dependent: :destroy
  has_many :audit_logs, dependent: :nullify

  enum :role, { viewer: 0, operator: 1, admin: 2 }, default: :viewer

  normalizes :email_address, with: ->(e) { e.strip.downcase }
  normalizes :name, with: ->(n) { n.strip }

  validates :email_address, presence: true, uniqueness: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :name, presence: true
  validates :role, presence: true
  validates :password, length: { minimum: 8 }, allow_nil: true

  scope :active, -> { where(active: true) }

  def can_manage_dns?
    operator? || admin?
  end

  def can_manage_settings?
    admin?
  end
end
