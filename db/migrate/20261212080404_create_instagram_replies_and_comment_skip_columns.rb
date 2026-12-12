# 3단계 저장 구조 — 봇 답글(11.3, PRD v0.8)과 댓글 건너뜀 기록 열(GEN-003).
class CreateInstagramRepliesAndCommentSkipColumns < ActiveRecord::Migration[8.1]
  def change
    create_table :instagram_replies do |t|
      t.references :instagram_comment, null: false, foreign_key: true, index: false
      t.string :status, null: false, default: "pending"
      t.text :text, null: false
      t.text :text_history
      t.string :hold_reason
      t.string :failure_kind
      t.string :failure_message
      t.string :mode, null: false
      t.string :model
      t.integer :generation_count, null: false, default: 1
      t.integer :prompt_tokens
      t.integer :completion_tokens
      t.string :instagram_reply_id
      t.datetime :posted_at
      t.datetime :approved_at
      t.string :rejected_reason

      t.timestamps
    end

    # GEN-011: 활성 답글(pending·posting·posted)은 댓글 1개에 1개만 —
    # 거절·보류·실패·삭제 행은 이력으로 남는다(RPL-011).
    add_index :instagram_replies, :instagram_comment_id,
              name: "index_instagram_replies_on_instagram_comment_id",
              unique: true,
              where: "status IN ('pending', 'posting', 'posted')"

    add_column :instagram_comments, :skip_reason, :string
    add_column :instagram_comments, :skip_at, :datetime
  end
end
