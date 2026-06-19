# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Game do
  it 'requires a unique np_communication_id' do
    create(:game, np_communication_id: 'NPWR20188_00')
    dup = build(:game, np_communication_id: 'NPWR20188_00')
    expect(dup).not_to be_valid
  end

  it 'has many account_games' do
    game = create(:game)
    create(:account_game, game: game)
    expect(game.account_games.count).to eq(1)
  end
end
