# frozen_string_literal: true

# 게시글 — F4 수집 대상(PRD 11.2). 연결 행이 아니라 instagram_account_id로 범위를 정한다(ACC-006).
class CreateInstagramPosts < ActiveRecord::Migration[8.1]
  def change
    create_table :instagram_posts do |t|
      t.string :instagram_account_id, null: false
      t.string :instagram_media_id, null: false
      t.string :permalink
      t.text :caption
      t.string :media_type
      t.string :media_product_type
      t.datetime :posted_at, null: false
      t.integer :comments_count
      t.datetime :scanned_at
      t.datetime :scan_started_at
      t.text :scan_cursor
      t.string :scan_error_code
      t.datetime :scan_failed_at

      t.timestamps
    end
    add_index :instagram_posts, :instagram_media_id, unique: true
    add_index :instagram_posts, [ :instagram_account_id, :posted_at ]
  end
end
