# frozen_string_literal: true

class CreateAccountTrophies < ActiveRecord::Migration[8.1]
  def change
    create_table :account_trophies do |t|
      t.references :account, null: false, foreign_key: true
      t.references :trophy, null: false, foreign_key: true
      t.boolean :earned, null: false, default: false
      t.datetime :earned_at
      t.timestamps
    end
    add_index :account_trophies, %i[account_id trophy_id], unique: true
  end
end
