# frozen_string_literal: true

# Renders the game comparison grid with search, filter, and sort controls.
class GamesController < ApplicationController
  def index
    @accounts = Account.order(:label)
    @games = filtered_games
    @progress_index = AccountGame.where(game_id: @games.map(&:id))
                                 .index_by { |ag| [ag.account_id, ag.game_id] }
  end

  private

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
