# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Accounts' do
  it 'lists accounts' do
    create(:account, label: 'Main')
    get accounts_path
    expect(response.body).to include('Main')
  end

  it 'creates an account' do
    expect do
      post accounts_path, params: { account: {
        label: 'Newest', account_id: '999', auth_mode: 'own_npsso', npsso: 'tok'
      } }
    end.to change(Account, :count).by(1)
  end

  it 'enqueues a sync job for one account' do
    account = create(:account)
    expect { post sync_account_path(account) }
      .to have_enqueued_job(AccountSyncJob).with(account.id)
  end

  it 'enqueues sync jobs for all accounts' do
    create_list(:account, 2)
    expect { post sync_all_accounts_path }
      .to have_enqueued_job(AccountSyncJob).twice
  end
end
