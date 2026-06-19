# frozen_string_literal: true

# Represents a PSN account's earned status for a specific trophy.
class AccountTrophy < ApplicationRecord
  belongs_to :account
  belongs_to :trophy

  validates :account_id, uniqueness: { scope: :trophy_id }
end
