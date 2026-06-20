# frozen_string_literal: true

class CreateAccounts < ActiveRecord::Migration[8.1]
  def change
    create_table :accounts do |t|
      t.string :label, null: false
      t.string :online_id
      t.string :account_id, null: false
      t.integer :auth_mode, null: false, default: 0
      t.text :npsso
      t.boolean :needs_reauth, null: false, default: false
      t.datetime :last_synced_at
      t.integer :trophy_level
      t.integer :level_progress
      t.integer :earned_platinum, null: false, default: 0
      t.integer :earned_gold, null: false, default: 0
      t.integer :earned_silver, null: false, default: 0
      t.integer :earned_bronze, null: false, default: 0
      t.timestamps
    end
    add_index :accounts, :label, unique: true
    add_index :accounts, :account_id, unique: true
  end
end
