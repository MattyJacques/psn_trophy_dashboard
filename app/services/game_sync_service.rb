# frozen_string_literal: true

# Fetches trophy definitions and earned status for a game from the PSN API.
class GameSyncService
  def initialize(game, accounts:, session_for: ->(account) { PsnSession.new(account, reader: Account.default_reader) })
    @game = game
    @accounts = accounts
    @session_for = session_for
  end

  def call
    return @game if @accounts.empty?

    sync_definitions
    @accounts.each { |account| sync_earned(account) }
    @game
  end

  private

  def sync_definitions
    any_session = @session_for.call(@accounts.first)
    data = any_session.trophies.title_trophies(
      np_communication_id: @game.np_communication_id,
      np_service_name: @game.np_service_name
    )
    @game.update!(trophy_set_version: data['trophySetVersion']) if data['trophySetVersion']
    data.fetch('trophies', []).each { |t| upsert_trophy(t) }
  end

  def upsert_trophy(data)
    trophy = @game.trophies.find_or_initialize_by(psn_trophy_id: data['trophyId'])
    trophy.update!(
      group_id: data['trophyGroupId'],
      trophy_type: data['trophyType'],
      name: data['trophyName'],
      detail: data['trophyDetail'],
      icon_url: data['trophyIconUrl'],
      hidden: data['trophyHidden'] || false
    )
  end

  def sync_earned(account)
    return unless @game.account_games.exists?(account: account)

    session = @session_for.call(account)
    earned = fetch_earned(session)
    by_id = @game.trophies.index_by(&:psn_trophy_id)
    earned.fetch('trophies', []).each do |row|
      trophy = by_id[row['trophyId']]
      upsert_account_trophy(account, trophy, row) if trophy
    end
  end

  def fetch_earned(session)
    session.trophies.earned_trophies(
      np_communication_id: @game.np_communication_id,
      np_service_name: @game.np_service_name,
      user_id: session.user_id
    )
  end

  def upsert_account_trophy(account, trophy, row)
    at = AccountTrophy.find_or_initialize_by(account: account, trophy: trophy)
    at.update!(earned: row['earned'] || false, earned_at: row['earnedDateTime'])
  end
end
