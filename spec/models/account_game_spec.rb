# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AccountGame do
  it 'is unique per account and game' do
    existing = create(:account_game)
    dup = build(:account_game, account: existing.account, game: existing.game)
    expect(dup).not_to be_valid
  end
end
