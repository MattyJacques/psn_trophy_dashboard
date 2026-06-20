# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AccountSyncService do
  let(:account) { create(:account) }
  let(:client) { instance_double(PSN::Client::Trophies) }
  let(:session) { instance_double(PsnSession, trophies: client, user_id: 'me') }

  let(:summary) do
    { 'trophyLevel' => 437, 'progress' => 40,
      'earnedTrophies' => { 'bronze' => 10, 'silver' => 5, 'gold' => 2, 'platinum' => 1 } }
  end

  let(:titles) do
    { 'trophyTitles' => [
      { 'npServiceName' => 'trophy2', 'npCommunicationId' => 'NPWR21575_00',
        'trophyTitleName' => 'Destiny 2', 'trophyTitleIconUrl' => 'https://icon',
        'trophyTitlePlatform' => 'PS5',
        'definedTrophies' => { 'bronze' => 30, 'silver' => 10, 'gold' => 4, 'platinum' => 1 },
        'progress' => 53,
        'earnedTrophies' => { 'bronze' => 15, 'silver' => 5, 'gold' => 2, 'platinum' => 0 },
        'hiddenFlag' => false, 'lastUpdatedDateTime' => '2021-03-17T21:58:18Z' }
    ] }
  end

  before do
    allow(client).to receive(:trophy_summary).with(user_id: 'me').and_return(summary)
    allow(client).to receive(:trophy_titles).with(user_id: 'me').and_return(titles)
  end

  it 'updates the account summary' do
    described_class.new(account, session: session).call
    expect(account.reload).to have_attributes(
      trophy_level: 437, level_progress: 40,
      earned_platinum: 1, earned_gold: 2, earned_silver: 5, earned_bronze: 10
    )
  end

  it 'creates the game and the account_game progress row' do
    described_class.new(account, session: session).call
    game = Game.find_by(np_communication_id: 'NPWR21575_00')
    expect(game).to have_attributes(title_name: 'Destiny 2', platform: 'PS5', total_bronze: 30)
    expect(account.account_games.find_by(game: game).progress).to eq(53)
  end

  it 'is idempotent and updates progress on re-sync' do
    described_class.new(account, session: session).call
    titles['trophyTitles'][0]['progress'] = 80
    described_class.new(account, session: session).call
    game = Game.find_by(np_communication_id: 'NPWR21575_00')
    expect(Game.count).to eq(1)
    expect(account.account_games.find_by(game: game).progress).to eq(80)
  end

  it 'sets last_synced_at' do
    expect { described_class.new(account, session: session).call }
      .to change { account.reload.last_synced_at }.from(nil)
  end
end
