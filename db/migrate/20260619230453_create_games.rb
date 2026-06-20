# frozen_string_literal: true

class CreateGames < ActiveRecord::Migration[8.1]
  def change
    create_table :games do |t|
      t.string :np_communication_id, null: false
      t.string :np_service_name, null: false
      t.string :title_name, null: false
      t.string :platform
      t.string :icon_url
      t.integer :total_platinum, null: false, default: 0
      t.integer :total_gold, null: false, default: 0
      t.integer :total_silver, null: false, default: 0
      t.integer :total_bronze, null: false, default: 0
      t.string :trophy_set_version
      t.timestamps
    end
    add_index :games, :np_communication_id, unique: true
  end
end
