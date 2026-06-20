# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Games index' do
  it 'shows a game owned by an account' do
    account = create(:account, label: 'Main')
    game = create(:game, title_name: 'Bloodborne')
    create(:account_game, account: account, game: game, progress: 75)

    get root_path

    expect(response.body).to include('Bloodborne')
    expect(response.body).to include('Main')
    expect(response.body).to include('75%')
  end

  it 'filters by title search' do
    create(:account_game, game: create(:game, title_name: 'Bloodborne'))
    create(:account_game, game: create(:game, title_name: 'Returnal'))

    get root_path, params: { q: 'blood' }

    expect(response.body).to include('Bloodborne')
    expect(response.body).not_to include('Returnal')
  end

  it 'filters to incomplete games' do
    create(:account_game, game: create(:game, title_name: 'Done'), progress: 100)
    create(:account_game, game: create(:game, title_name: 'WIP'), progress: 40)

    get root_path, params: { filter: 'incomplete' }

    expect(response.body).to include('WIP')
    expect(response.body).not_to include('Done')
  end
end
