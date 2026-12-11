# frozen_string_literal: true

# 댓글·대댓글 — F4 수집 결과(PRD 11.2). 같은 댓글 중복 저장 금지(COL-002, instagram_comment_id unique).
class CreateInstagramComments < ActiveRecord::Migration[8.1]
  def change
    create_table :instagram_comments do |t|
      t.references :instagram_post, null: false, foreign_key: true, index: true
      t.references :parent, null: true, foreign_key: { to_table: :instagram_comments }, index: true
      t.string :instagram_comment_id, null: false
      t.string :username
      t.text :text
      t.datetime :commented_at
      t.integer :like_count
      t.boolean :hidden, null: false, default: false
      t.boolean :deleted_on_instagram, null: false, default: false
      t.string :author_kind, null: false
      t.boolean :collected_with_bot_on, null: false, default: false
      t.datetime :last_seen_at

      t.timestamps
    end
    add_index :instagram_comments, :instagram_comment_id, unique: true
    add_index :instagram_comments, :author_kind
  end
end
