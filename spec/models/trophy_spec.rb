# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Trophy do
  it 'is unique per game and psn_trophy_id' do
    existing = create(:trophy)
    dup = build(:trophy, game: existing.game, psn_trophy_id: existing.psn_trophy_id)
    expect(dup).not_to be_valid
  end
end
