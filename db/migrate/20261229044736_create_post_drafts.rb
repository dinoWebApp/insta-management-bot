# frozen_string_literal: true

# 게시글 생성(F10) 초안 — 사진 캐러셀 + 캡션. 저장 구조는 _workspace/01_plan.md(게시글 생성 F10)을
# 따른다. 이미지는 Active Storage 대신 storage/uploads/<image_token>/ 아래 파일로 저장한다
# (Batch A 결정 유지 — image_processing 젬 미사용).
class CreatePostDrafts < ActiveRecord::Migration[8.1]
  def change
    create_table :post_drafts do |t|
      t.string :image_token, null: false
      t.text :description, null: false
      t.text :memo
      t.text :caption
      t.json :caption_history, null: false, default: []
      t.string :status, null: false, default: "draft"
      t.integer :images_count, null: false, default: 0
      t.string :failure_kind
      t.string :failure_message
      t.datetime :published_at

      t.timestamps
    end
    add_index :post_drafts, :image_token, unique: true
    add_index :post_drafts, :status
  end
end
