# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Game checklist mode' do
  let(:game) { create(:game) }
  let(:newest) { create(:account, label: 'Newest') }
  let(:veteran) { create(:account, label: 'Veteran') }

  before do
    create(:account_game, account: newest, game: game)
    create(:account_game, account: veteran, game: game)
    allow(GameSyncService).to receive(:new).and_return(instance_double(GameSyncService, call: game))
  end

  it 'marks trophies the target still needs and shows who else has them' do
    trophy = create(:trophy, game: game, name: 'Tough One')
    create(:account_trophy, account: newest, trophy: trophy, earned: false)
    create(:account_trophy, account: veteran, trophy: trophy, earned: true)

    get game_path(game, target: newest.id)

    expect(response.body).to include('already earned on Veteran')
    expect(response.body).not_to include('opacity-40')
  end

  it 'greys out trophies the target has already earned', :aggregate_failures do
    trophy = create(:trophy, game: game, name: 'Easy Win')
    create(:account_trophy, account: newest, trophy: trophy, earned: true)
    create(:account_trophy, account: veteran, trophy: trophy, earned: true)

    get game_path(game, target: newest.id)

    expect(response.body).to include('opacity-40')
    expect(response.body).not_to include('already earned on')
  end
end
