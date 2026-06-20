# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Sync feedback' do
  it 'shows a flash after triggering a sync' do
    account = create(:account, label: 'Main')
    post sync_account_path(account)
    follow_redirect!
    expect(response.body).to include('Syncing Main')
  end

  it 'marks needs-reauth accounts on the grid' do
    account = create(:account, label: 'Main', needs_reauth: true)
    create(:account_game, account: account, game: create(:game))
    get root_path
    expect(response.body).to include('needs re-auth')
  end
end
