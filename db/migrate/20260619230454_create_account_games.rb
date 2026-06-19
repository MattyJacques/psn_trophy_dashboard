# frozen_string_literal: true

class CreateAccountGames < ActiveRecord::Migration[8.1]
  def change
    create_table :account_games do |t|
      t.references :account, null: false, foreign_key: true
      t.references :game, null: false, foreign_key: true
      t.integer :progress, null: false, default: 0
      t.integer :earned_platinum, null: false, default: 0
      t.integer :earned_gold, null: false, default: 0
      t.integer :earned_silver, null: false, default: 0
      t.integer :earned_bronze, null: false, default: 0
      t.datetime :last_played_at
      t.boolean :hidden, null: false, default: false
      t.timestamps
    end
    add_index :account_games, %i[account_id game_id], unique: true
  end
end
