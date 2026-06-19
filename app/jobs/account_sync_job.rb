# frozen_string_literal: true

# Runs AccountSyncService in a background job; flags needs_reauth on auth failure.
class AccountSyncJob < ApplicationJob
  queue_as :default

  def perform(account_id)
    account = Account.find(account_id)
    AccountSyncService.new(account).call
  rescue PSN::Client::Error
    account&.update!(needs_reauth: true)
  end
end
