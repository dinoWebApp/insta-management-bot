# frozen_string_literal: true

# 말투 학습 예시 쌍 — F3(PRD 11.2). "방문자 댓글 → 계정주인 대댓글" 1쌍을 저장한다(LRN-001).
class ToneExample < ApplicationRecord
  belongs_to :source_comment, class_name: "InstagramComment", inverse_of: :tone_example

  validates :source_comment_id, presence: true, uniqueness: true
  validates :comment_text, :reply_text, :replied_at, presence: true

  scope :newest_first, -> { order(replied_at: :desc, id: :desc) }
end
