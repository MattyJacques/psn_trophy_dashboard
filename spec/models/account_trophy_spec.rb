# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AccountTrophy do
  it 'is unique per account and trophy' do
    existing = create(:account_trophy)
    dup = build(:account_trophy, account: existing.account, trophy: existing.trophy)
    expect(dup).not_to be_valid
  end
end
