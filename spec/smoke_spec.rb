# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'smoke' do # rubocop:disable RSpec/DescribeClass
  it 'boots' do
    expect(Rails.application).to be_present
  end
end
