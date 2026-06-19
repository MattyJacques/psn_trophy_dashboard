# frozen_string_literal: true

class CreateTrophies < ActiveRecord::Migration[8.1]
  def change
    create_table :trophies do |t|
      t.references :game, null: false, foreign_key: true
      t.integer :psn_trophy_id, null: false
      t.string :group_id
      t.string :trophy_type
      t.string :name
      t.text :detail
      t.string :icon_url
      t.boolean :hidden, null: false, default: false
      t.timestamps
    end
    add_index :trophies, %i[game_id psn_trophy_id], unique: true
  end
end
