class AuditLog < ApplicationRecord
  belongs_to :user, optional: true
  belongs_to :pdns_server, optional: true

  validates :action, presence: true
  validates :target_type, presence: true
  validates :target_identifier, presence: true

  scope :recent, -> { order(created_at: :desc, id: :desc) }

  def readonly?
    persisted?
  end
end
