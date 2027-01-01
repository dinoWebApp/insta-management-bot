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

ActiveRecord::Schema[8.1].define(version: 2027_01_01_000000) do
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
    t.string "learning_state"
    t.datetime "learning_started_at"
    t.string "learning_error_code"
    t.text "learning_error_message"
    t.integer "learning_post_count"
    t.datetime "auto_stopped_at"
    t.boolean "generate_backlog_replies", default: false, null: false
    t.index ["singleton_key"], name: "index_bot_settings_on_singleton_key", unique: true
  end

  create_table "collection_states", force: :cascade do |t|
    t.integer "singleton_key", default: 0, null: false
    t.datetime "last_attempt_at"
    t.datetime "last_success_at"
    t.datetime "locked_at"
    t.datetime "paused_until"
    t.string "pause_reason"
    t.text "pause_message"
    t.integer "consecutive_failures", default: 0, null: false
    t.string "last_error_code"
    t.text "last_error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["singleton_key"], name: "index_collection_states_on_singleton_key", unique: true
  end

  create_table "instagram_comments", force: :cascade do |t|
    t.integer "instagram_post_id", null: false
    t.integer "parent_id"
    t.string "instagram_comment_id", null: false
    t.string "username"
    t.text "text"
    t.datetime "commented_at"
    t.integer "like_count"
    t.boolean "hidden", default: false, null: false
    t.boolean "deleted_on_instagram", default: false, null: false
    t.string "author_kind", null: false
    t.boolean "collected_with_bot_on", default: false, null: false
    t.datetime "last_seen_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "skip_reason"
    t.datetime "skip_at"
    t.index ["author_kind"], name: "index_instagram_comments_on_author_kind"
    t.index ["instagram_comment_id"], name: "index_instagram_comments_on_instagram_comment_id", unique: true
    t.index ["instagram_post_id"], name: "index_instagram_comments_on_instagram_post_id"
    t.index ["parent_id"], name: "index_instagram_comments_on_parent_id"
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
    t.string "status", null: false
    t.datetime "connected_at", null: false
    t.string "last_error_code"
    t.text "last_error_message"
    t.string "last_check_state"
    t.datetime "last_check_attempted_at"
    t.string "last_check_error_code"
    t.text "last_check_error_message"
    t.integer "api_usage_percent"
    t.datetime "api_usage_checked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["instagram_account_id"], name: "index_instagram_connections_on_instagram_account_id", unique: true
    t.index ["singleton_key"], name: "index_instagram_connections_on_singleton_key", unique: true
  end

  create_table "instagram_posts", force: :cascade do |t|
    t.string "instagram_account_id", null: false
    t.string "instagram_media_id", null: false
    t.string "permalink"
    t.text "caption"
    t.string "media_type"
    t.string "media_product_type"
    t.datetime "posted_at", null: false
    t.integer "comments_count"
    t.datetime "scanned_at"
    t.datetime "scan_started_at"
    t.text "scan_cursor"
    t.string "scan_error_code"
    t.datetime "scan_failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["instagram_account_id", "posted_at"], name: "index_instagram_posts_on_instagram_account_id_and_posted_at"
    t.index ["instagram_media_id"], name: "index_instagram_posts_on_instagram_media_id", unique: true
  end

  create_table "instagram_replies", force: :cascade do |t|
    t.integer "instagram_comment_id", null: false
    t.string "status", default: "pending", null: false
    t.text "text", null: false
    t.text "text_history"
    t.string "hold_reason"
    t.string "failure_kind"
    t.string "failure_message"
    t.string "mode", null: false
    t.string "model"
    t.integer "generation_count", default: 1, null: false
    t.integer "prompt_tokens"
    t.integer "completion_tokens"
    t.string "instagram_reply_id"
    t.datetime "posted_at"
    t.datetime "approved_at"
    t.string "rejected_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["instagram_comment_id"], name: "index_instagram_replies_on_instagram_comment_id", unique: true, where: "status IN ('pending', 'posting', 'posted')"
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

  create_table "post_drafts", force: :cascade do |t|
    t.string "image_token", null: false
    t.text "description", null: false
    t.text "memo"
    t.text "caption"
    t.json "caption_history", default: [], null: false
    t.string "status", default: "draft", null: false
    t.integer "images_count", default: 0, null: false
    t.string "failure_kind"
    t.string "failure_message"
    t.datetime "published_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "scheduled_at"
    t.index ["image_token"], name: "index_post_drafts_on_image_token", unique: true
    t.index ["scheduled_at"], name: "index_post_drafts_on_scheduled_at"
    t.index ["status"], name: "index_post_drafts_on_status"
  end

  create_table "reciprocal_visits", force: :cascade do |t|
    t.string "username", null: false
    t.datetime "reciprocated_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["username"], name: "index_reciprocal_visits_on_username", unique: true
  end

  create_table "tone_examples", force: :cascade do |t|
    t.integer "source_comment_id", null: false
    t.text "comment_text", null: false
    t.text "reply_text", null: false
    t.datetime "replied_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["source_comment_id"], name: "index_tone_examples_on_source_comment_id", unique: true
  end

  add_foreign_key "instagram_comments", "instagram_comments", column: "parent_id"
  add_foreign_key "instagram_comments", "instagram_posts"
  add_foreign_key "instagram_connection_checks", "instagram_connections"
  add_foreign_key "instagram_replies", "instagram_comments"
  add_foreign_key "tone_examples", "instagram_comments", column: "source_comment_id"
end
