# frozen_string_literal: true

require 'rails_helper'

RSpec.describe GameSyncService do
  let(:game) { create(:game, np_service_name: 'trophy2', np_communication_id: 'NPWR20188_00') }
  let(:account) { create(:account) }
  let(:client) { instance_double(PSN::Client::Trophies) }
  let(:session) { instance_double(PsnSession, trophies: client, user_id: 'me') }

  let(:definitions) do
    { 'trophySetVersion' => '01.00', 'trophies' => [
      { 'trophyId' => 0, 'trophyHidden' => false, 'trophyType' => 'platinum',
        'trophyName' => 'All Done', 'trophyDetail' => 'Earn them all', 'trophyIconUrl' => 'https://t0',
        'trophyGroupId' => 'default' }
    ] }
  end

  let(:earned) do
    { 'trophies' => [
      { 'trophyId' => 0, 'earned' => true, 'earnedDateTime' => '2020-11-20T23:53:13Z' }
    ] }
  end

  before do
    create(:account_game, account: account, game: game)
    allow(client).to receive(:title_trophies)
      .with(np_communication_id: 'NPWR20188_00', np_service_name: 'trophy2').and_return(definitions)
    allow(client).to receive(:earned_trophies)
      .with(np_communication_id: 'NPWR20188_00', np_service_name: 'trophy2', user_id: 'me').and_return(earned)
  end

  def run
    described_class.new(game, accounts: [account], session_for: ->(_a) { session }).call
  end

  it 'upserts trophy definitions' do
    run
    trophy = game.trophies.find_by(psn_trophy_id: 0)
    expect(trophy).to have_attributes(name: 'All Done', trophy_type: 'platinum', hidden: false)
  end

  it 'records earned status per account' do
    run
    trophy = game.trophies.find_by(psn_trophy_id: 0)
    at = AccountTrophy.find_by(account: account, trophy: trophy)
    expect(at.earned).to be(true)
    expect(at.earned_at).to be_present
  end

  it 'updates the trophy set version' do
    run
    expect(game.reload.trophy_set_version).to eq('01.00')
  end

  it 'is idempotent' do
    run
    run
    expect(game.trophies.count).to eq(1)
    expect(AccountTrophy.count).to eq(1)
  end

  context 'when an account has no AccountGame for the game' do
    let(:unowned_account) { create(:account) }
    let(:unowned_client) { instance_double(PSN::Client::Trophies) }
    let(:unowned_session) { instance_double(PsnSession, trophies: unowned_client, user_id: 'other') }

    it 'skips earned-trophy sync for that account' do
      allow(unowned_client).to receive(:title_trophies)
        .with(np_communication_id: 'NPWR20188_00', np_service_name: 'trophy2').and_return(definitions)
      allow(unowned_client).to receive(:earned_trophies)

      session_for = lambda do |a|
        a == account ? session : unowned_session
      end

      described_class.new(game, accounts: [account, unowned_account], session_for: session_for).call

      trophy = game.trophies.find_by(psn_trophy_id: 0)
      expect(AccountTrophy.where(account: unowned_account, trophy: trophy)).not_to exist
      expect(unowned_client).not_to have_received(:earned_trophies)
    end
  end

  context 'when accounts list is empty' do
    it 'does not raise and creates no trophies' do
      expect do
        described_class.new(game, accounts: [], session_for: ->(_a) { session }).call
      end.not_to raise_error
      expect(game.trophies.count).to eq(0)
    end
  end
end
