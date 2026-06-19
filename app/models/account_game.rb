# frozen_string_literal: true

# Represents a PSN account's progress record for a specific game.
class AccountGame < ApplicationRecord
  belongs_to :account
  belongs_to :game

  validates :account_id, uniqueness: { scope: :game_id }
end
