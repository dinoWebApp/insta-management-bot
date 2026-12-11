# frozen_string_literal: true

# 말투 학습 예시 쌍 — F3(PRD 11.2). "방문자 댓글 → 계정주인 대댓글" 1쌍(원 댓글당 1행 — LRN-001·002).
class CreateToneExamples < ActiveRecord::Migration[8.1]
  def change
    create_table :tone_examples do |t|
      t.references :source_comment, null: false,
                    foreign_key: { to_table: :instagram_comments },
                    index: { unique: true }
      t.text :comment_text, null: false
      t.text :reply_text, null: false
      t.datetime :replied_at, null: false

      t.timestamps
    end
  end
end
