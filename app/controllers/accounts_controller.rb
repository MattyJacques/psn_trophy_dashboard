# frozen_string_literal: true

# Handles CRUD for PSN accounts and triggers background sync jobs.
class AccountsController < ApplicationController
  before_action :set_account, only: %i[edit update destroy sync]

  def index = (@accounts = Account.order(:label))
  def new = (@account = Account.new)
  def edit; end

  def create
    @account = Account.new(account_params)
    if @account.save
      redirect_to accounts_path, notice: t('accounts.created')
    else
      render :new, status: :unprocessable_content
    end
  end

  def update
    if @account.update(account_params)
      redirect_to accounts_path, notice: t('accounts.updated')
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @account.destroy
    redirect_to accounts_path, notice: t('accounts.destroyed')
  end

  def sync
    AccountSyncJob.perform_later(@account.id)
    redirect_to accounts_path, notice: t('accounts.sync_started', label: @account.label)
  end

  def sync_all
    Account.find_each { |a| AccountSyncJob.perform_later(a.id) }
    redirect_to accounts_path, notice: t('accounts.sync_all_started')
  end

  private

  def set_account = (@account = Account.find(params.expect(:id)))

  def account_params
    params.expect(account: %i[label online_id account_id auth_mode npsso])
  end
end
