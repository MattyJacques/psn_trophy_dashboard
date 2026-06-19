# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PsnSession do
  let(:trophies_client) { instance_double(PSN::Client::Trophies) }

  before do
    allow(PSN::Client::Trophies).to receive(:new).and_return(trophies_client)
  end

  it "sets PSN_NPSSO to the account's own npsso during authentication" do
    account = create(:account, auth_mode: :own_npsso, npsso: 'my-token')
    npsso_during_auth = nil
    allow(PSN::Client::Auth).to receive(:authenticate) do
      npsso_during_auth = ENV.fetch('PSN_NPSSO', nil)
      'access-token'
    end

    described_class.new(account).trophies

    expect(npsso_during_auth).to eq('my-token')
    expect(PSN::Client::Trophies).to have_received(:new).with('access-token')
  end

  it "returns the trophies client and user_id 'me' for own_npsso accounts" do
    account = create(:account, auth_mode: :own_npsso, npsso: 'my-token')
    allow(PSN::Client::Auth).to receive(:authenticate).and_return('access-token')

    session = described_class.new(account)

    expect(session.trophies).to eq(trophies_client)
    expect(session.user_id).to eq('me')
  end

  it 'authenticates with a reader and uses the account_id for public accounts' do
    reader = create(:account, auth_mode: :own_npsso, npsso: 'reader-token')
    account = create(:account, :public_account, account_id: '555')
    allow(PSN::Client::Auth).to receive(:authenticate) do
      expect(ENV.fetch('PSN_NPSSO')).to eq('reader-token')
      'access-token'
    end

    session = described_class.new(account, reader: reader)

    expect(session.user_id).to eq('555')
    expect(session.trophies).to eq(trophies_client)
  end

  it 'raises when a public account has no reader' do
    account = create(:account, :public_account)
    expect { described_class.new(account).trophies }
      .to raise_error(PsnSession::NoReaderError)
  end
end
