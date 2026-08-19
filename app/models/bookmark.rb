class Bookmark < ApplicationRecord
  belongs_to :manual

  validates :viewer_id, presence: true, uniqueness: { scope: :manual_id }
end
