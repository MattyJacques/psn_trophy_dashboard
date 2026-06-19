# frozen_string_literal: true

# Authenticates a PSN account via the psn-client gem and exposes trophies/user_id.
class PsnSession
  class NoReaderError < StandardError; end

  def initialize(account, reader: nil)
    @account = account
    @reader = reader
  end

  def trophies
    @trophies ||= PSN::Client::Trophies.new(access_token)
  end

  def user_id
    @account.auth_mode_public? ? @account.account_id : 'me'
  end

  private

  def access_token
    npsso = authenticating_account.npsso
    previous = ENV.fetch('PSN_NPSSO', nil)
    ENV['PSN_NPSSO'] = npsso
    PSN::Client::Auth.authenticate
  ensure
    ENV['PSN_NPSSO'] = previous
  end

  def authenticating_account
    return @account if @account.auth_mode_own_npsso?

    reader = @reader || Account.auth_mode_own_npsso.first
    raise NoReaderError, 'no own_npsso account available to read public data' unless reader

    reader
  end
end
