# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AccountSyncJob do
  let(:account) { create(:account) }

  it 'runs the sync service for the account' do
    service = instance_double(AccountSyncService, call: account)
    allow(AccountSyncService).to receive(:new).and_return(service)

    described_class.perform_now(account.id)

    expect(service).to have_received(:call)
  end

  it 'flags needs_reauth when authentication fails' do
    service = instance_double(AccountSyncService)
    allow(AccountSyncService).to receive(:new).and_return(service)
    allow(service).to receive(:call).and_raise(PSN::Client::Error)

    described_class.perform_now(account.id)

    expect(account.reload.needs_reauth).to be(true)
  end
end
