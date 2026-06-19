# frozen_string_literal: true

FactoryBot.define do
  factory :trophy do
    game
    sequence(:psn_trophy_id) { |n| n }
    group_id { 'default' }
    trophy_type { 'bronze' }
    name { 'First Steps' }
    detail { 'Do the thing.' }
    hidden { false }
  end
end
