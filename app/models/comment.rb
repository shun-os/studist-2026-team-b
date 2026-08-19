class Comment < ApplicationRecord
  belongs_to :manual
  belongs_to :step, optional: true

  validates :viewer_id, presence: true
  validates :body, presence: true, length: { maximum: 200 }
  validates :author_name, presence: true, length: { maximum: 50 }

  scope :recent_first, -> { order(created_at: :desc) }
end
