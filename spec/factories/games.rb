# frozen_string_literal: true

FactoryBot.define do
  factory :game do
    sequence(:np_communication_id) { |n| "NPWR#{10_000 + n}_00" }
    np_service_name { 'trophy2' }
    title_name { "Astro's Playroom" }
    platform { 'PS5' }
    total_platinum { 1 }
    total_gold { 2 }
    total_silver { 5 }
    total_bronze { 20 }
  end
end
