class RecordTemplate < ApplicationRecord
  has_many :record_template_items, dependent: :destroy
  accepts_nested_attributes_for :record_template_items, allow_destroy: true, reject_if: :all_blank

  normalizes :name, with: ->(n) { n.strip }

  validates :name, presence: true, uniqueness: true

  scope :ordered, -> { order(:name) }
end
