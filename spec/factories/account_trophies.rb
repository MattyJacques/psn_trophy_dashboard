# frozen_string_literal: true

FactoryBot.define do
  factory :account_trophy do
    account
    trophy
    earned { false }
  end
end
