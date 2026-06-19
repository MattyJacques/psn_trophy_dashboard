# frozen_string_literal: true

FactoryBot.define do
  factory :account_game do
    account
    game
    progress { 50 }
  end
end
