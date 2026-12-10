# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_10_035109) do
  create_table "bot_settings", force: :cascade do |t|
    t.integer "singleton_key", default: 0, null: false
    t.boolean "enabled", default: false, null: false
    t.string "mode", default: "auto", null: false
    t.integer "collection_interval_minutes", default: 1, null: false
    t.integer "target_post_days", default: 30, null: false
    t.integer "reply_validity_hours", default: 24, null: false
    t.integer "hourly_send_limit", default: 20, null: false
    t.integer "reply_max_length", default: 500, null: false
    t.text "tone_guide"
    t.text "blocked_usernames", default: "[]", null: false
    t.text "blocked_keywords", default: "[]", null: false
    t.string "ai_model", default: "glm-5.3-flash", null: false
    t.text "tone_profile"
    t.datetime "learned_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["singleton_key"], name: "index_bot_settings_on_singleton_key", unique: true
  end

  create_table "instagram_connection_checks", force: :cascade do |t|
    t.integer "instagram_connection_id"
    t.string "state", null: false
    t.string "token_last4", null: false
    t.text "access_token"
    t.string "step_account", null: false
    t.string "step_media", null: false
    t.string "step_comments", null: false
    t.integer "failed_step"
    t.string "error_code"
    t.text "error_message"
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["instagram_connection_id"], name: "index_instagram_connection_checks_on_instagram_connection_id"
  end

  create_table "instagram_connections", force: :cascade do |t|
    t.integer "singleton_key", default: 0, null: false
    t.string "instagram_account_id", null: false
    t.string "username", null: false
    t.string "name"
    t.integer "followers_count"
    t.integer "media_count"
    t.text "access_token", null: false
    t.string "token_last4", null: false
    t.datetime "token_issued_at", null: false
    t.datetime "token_refreshed_at"
    t.datetime "token_expires_at", null: false
    t.string "status", null: false
    t.datetime "connected_at", null: false
    t.string "last_error_code"
    t.text "last_error_message"
    t.string "last_refresh_state"
    t.datetime "last_refresh_attempted_at"
    t.string "last_refresh_error_code"
    t.text "last_refresh_error_message"
    t.integer "api_usage_percent"
    t.datetime "api_usage_checked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["instagram_account_id"], name: "index_instagram_connections_on_instagram_account_id", unique: true
    t.index ["singleton_key"], name: "index_instagram_connections_on_singleton_key", unique: true
  end

  create_table "operators", force: :cascade do |t|
    t.string "login_id", null: false
    t.string "password_digest", null: false
    t.datetime "last_logged_in_at"
    t.integer "singleton_key", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["login_id"], name: "index_operators_on_login_id", unique: true
    t.index ["singleton_key"], name: "index_operators_on_singleton_key", unique: true
  end

  add_foreign_key "instagram_connection_checks", "instagram_connections"
end
