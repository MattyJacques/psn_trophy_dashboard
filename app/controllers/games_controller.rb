# frozen_string_literal: true

# Renders the game comparison grid with search, filter, and sort controls.
class GamesController < ApplicationController
  def index
    @accounts = Account.order(:label)
    @games = filtered_games
    @progress_index = AccountGame.where(game_id: @games.map(&:id))
                                 .index_by { |ag| [ag.account_id, ag.game_id] }
  end

  def show
    @game = Game.find(params.expect(:id))
    @accounts = @game.accounts.order(:label)
    GameSyncService.new(@game, accounts: @accounts.to_a).call if @game.trophies.none?
    @trophies = @game.trophies.order(:psn_trophy_id)
    @earned_index = build_earned_index(@trophies)
    @target = find_target_account
  end

  private

  def find_target_account
    @accounts.find { |a| a.id.to_s == params[:target].to_s }
  end

  def build_earned_index(trophies)
    AccountTrophy.where(trophy_id: trophies.map(&:id))
                 .index_by { |at| [at.account_id, at.trophy_id] }
  end

  def filtered_games
    scope = Game.joins(:account_games).distinct
    scope = scope.where('title_name LIKE ?', "%#{params[:q]}%") if params[:q].present?
    scope = scope.where(platform: params[:platform]) if params[:platform].present?
    scope = apply_filter(scope)
    apply_sort(scope)
  end

  def apply_filter(scope) # rubocop:disable Metrics/MethodLength
    case params[:filter]
    when 'incomplete'
      scope.where(account_games: { progress: 0...100 })
    when 'platinum'
      scope.where(account_games: { earned_platinum: 1.. })
    when 'owned_by_newest'
      newest = Account.order(:created_at).last
      newest ? scope.where(account_games: { account_id: newest.id }) : scope
    else
      scope
    end
  end

  def apply_sort(scope)
    case params[:sort]
    when 'progress'
      scope.order('account_games.progress DESC')
    else
      scope.order(:title_name)
    end
  end
end
