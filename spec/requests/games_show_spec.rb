# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Game show' do
  let(:game) { create(:game, title_name: "Astro's Playroom") }
  let(:account) { create(:account, label: 'Main') }

  before { create(:account_game, account: account, game: game) }

  it 'triggers a game sync when no trophies are cached' do
    service = instance_double(GameSyncService, call: game)
    allow(GameSyncService).to receive(:new).and_return(service)

    get game_path(game)

    expect(GameSyncService).to have_received(:new).with(game, accounts: [account])
  end

  it 'renders cached trophies with earned status', :aggregate_failures do
    allow(GameSyncService).to receive(:new).and_return(instance_double(GameSyncService, call: game))
    trophy = create(:trophy, game: game, name: 'All Done')
    create(:account_trophy, account: account, trophy: trophy, earned: true)

    get game_path(game)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('All Done')
    expect(response.body).to include('Main')
    expect(response.body).to include('✓')
  end
end
