# frozen_string_literal: true

# Represents a global trophy definition within a PSN game's trophy set.
class Trophy < ApplicationRecord
  belongs_to :game
  has_many :account_trophies, dependent: :destroy

  validates :psn_trophy_id, uniqueness: { scope: :game_id }
end
