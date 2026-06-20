# frozen_string_literal: true

# View helpers for the games grid.
module GamesHelper
  def progress_for(progress_index, account, game)
    progress_index[[account.id, game.id]]
  end
end
