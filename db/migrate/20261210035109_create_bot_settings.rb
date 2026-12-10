class CreateBotSettings < ActiveRecord::Migration[8.1]
  def change
    create_table :bot_settings do |t|
      t.integer :singleton_key, null: false, default: 0
      t.boolean :enabled, null: false, default: false
      t.string :mode, null: false, default: "auto"
      t.integer :collection_interval_minutes, null: false, default: 1
      t.integer :target_post_days, null: false, default: 30
      t.integer :reply_validity_hours, null: false, default: 24
      t.integer :hourly_send_limit, null: false, default: 20
      t.integer :reply_max_length, null: false, default: 500
      t.text :tone_guide
      t.text :blocked_usernames, null: false, default: "[]"
      t.text :blocked_keywords, null: false, default: "[]"
      t.string :ai_model, null: false, default: "glm-5.3-flash"
      t.text :tone_profile
      t.datetime :learned_at
      t.timestamps
    end
    add_index :bot_settings, :singleton_key, unique: true
  end
end
