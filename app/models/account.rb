# frozen_string_literal: true

# Represents a PSN user account with optional NPSSO authentication.
class Account < ApplicationRecord
  encrypts :npsso

  enum :auth_mode, { own_npsso: 0, public: 1 }, prefix: true

  has_many :account_games, dependent: :destroy
  has_many :games, through: :account_games
  has_many :account_trophies, dependent: :destroy

  validates :label, presence: true, uniqueness: true
  validates :account_id, presence: true, uniqueness: true
  validates :npsso, presence: true, if: :auth_mode_own_npsso?

  def self.default_reader
    auth_mode_own_npsso.first
  end
end
