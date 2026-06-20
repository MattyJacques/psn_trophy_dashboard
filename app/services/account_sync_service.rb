# frozen_string_literal: true

# Syncs an account's trophy summary and game list from the PSN API.
class AccountSyncService
  def initialize(account, session: PsnSession.new(account))
    @account = account
    @session = session
  end

  def call
    sync_summary
    sync_titles
    @account.update!(last_synced_at: Time.current, needs_reauth: false)
    @account
  end

  private

  def client = @session.trophies
  def user_id = @session.user_id

  def sync_summary
    data = client.trophy_summary(user_id: user_id)
    earned = data.fetch('earnedTrophies', {})
    @account.update!(
      trophy_level: data['trophyLevel'],
      level_progress: data['progress'],
      earned_platinum: earned['platinum'].to_i,
      earned_gold: earned['gold'].to_i,
      earned_silver: earned['silver'].to_i,
      earned_bronze: earned['bronze'].to_i
    )
  end

  def sync_titles
    client.trophy_titles(user_id: user_id).fetch('trophyTitles', []).each do |title|
      game = upsert_game(title)
      upsert_account_game(game, title)
    end
  end

  def upsert_game(title)
    game = Game.find_or_initialize_by(np_communication_id: title['npCommunicationId'])
    game.update!(game_attrs(title))
    game
  end

  def game_attrs(title)
    defined = title.fetch('definedTrophies', {})
    { np_service_name: title['npServiceName'], title_name: title['trophyTitleName'],
      platform: title['trophyTitlePlatform'], icon_url: title['trophyTitleIconUrl'],
      total_platinum: defined['platinum'].to_i, total_gold: defined['gold'].to_i,
      total_silver: defined['silver'].to_i, total_bronze: defined['bronze'].to_i }
  end

  def upsert_account_game(game, title)
    ag = @account.account_games.find_or_initialize_by(game: game)
    ag.update!(account_game_attrs(title))
  end

  def account_game_attrs(title)
    earned = title.fetch('earnedTrophies', {})
    { progress: title['progress'].to_i, earned_platinum: earned['platinum'].to_i,
      earned_gold: earned['gold'].to_i, earned_silver: earned['silver'].to_i,
      earned_bronze: earned['bronze'].to_i, last_played_at: title['lastUpdatedDateTime'],
      hidden: title['hiddenFlag'] || false }
  end
end
