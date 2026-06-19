# frozen_string_literal: true

# Represents a PSN game's global trophy set definition.
class Game < ApplicationRecord
  has_many :account_games, dependent: :destroy
  has_many :accounts, through: :account_games
  has_many :trophies, dependent: :destroy

  validates :np_communication_id, presence: true, uniqueness: true
  validates :title_name, presence: true
end
