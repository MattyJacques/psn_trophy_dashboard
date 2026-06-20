# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Account do
  it 'requires a unique label' do
    create(:account, label: 'Main')
    dup = build(:account, label: 'Main')
    expect(dup).not_to be_valid
  end

  it 'requires npsso for own_npsso accounts' do
    account = build(:account, auth_mode: :own_npsso, npsso: nil)
    expect(account).not_to be_valid
  end

  it 'allows public accounts without npsso' do
    account = build(:account, :public_account)
    expect(account).to be_valid
  end

  it 'encrypts the npsso at rest' do
    account = create(:account, npsso: 'secret-token')
    raw = described_class.connection.select_value("SELECT npsso FROM accounts WHERE id = #{account.id}")
    expect(raw).not_to include('secret-token')
  end

  it 'exposes the first own_npsso account as the default reader' do
    create(:account, :public_account)
    reader = create(:account, auth_mode: :own_npsso)
    expect(described_class.default_reader).to eq(reader)
  end

  it 'returns nil when there are no own_npsso accounts' do
    create(:account, :public_account)
    expect(described_class.default_reader).to be_nil
  end
end
