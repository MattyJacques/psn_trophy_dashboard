# frozen_string_literal: true

FactoryBot.define do
  factory :account do
    sequence(:label) { |n| "Account #{n}" }
    sequence(:account_id) { |n| "100000000000000#{n}" }
    online_id { 'tester' }
    auth_mode { :own_npsso }
    npsso { 'npsso-token' }

    trait :public_account do
      auth_mode { :public }
      npsso { nil }
    end
  end
end
