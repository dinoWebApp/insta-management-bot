# frozen_string_literal: true

# 댓글·대댓글 — F4 수집 결과(PRD 11.2). 같은 댓글은 하나만 저장한다(COL-002).
class InstagramComment < ApplicationRecord
  AUTHOR_KINDS = %w[visitor owner bot].freeze

  belongs_to :instagram_post
  belongs_to :parent, class_name: "InstagramComment", optional: true, inverse_of: :replies
  has_many :replies, class_name: "InstagramComment", foreign_key: :parent_id, inverse_of: :parent
  has_one :tone_example, foreign_key: :source_comment_id, dependent: :destroy, inverse_of: :source_comment

  validates :instagram_comment_id, presence: true, uniqueness: true
  validates :instagram_post_id, presence: true
  validates :author_kind, presence: true, inclusion: { in: AUTHOR_KINDS }

  scope :top_level, -> { where(parent_id: nil) }
  scope :newest_first, -> { order(commented_at: :desc, id: :desc) }
  scope :by_kind, ->(kind) { where(author_kind: kind) }
  scope :visible, -> { where(deleted_on_instagram: false) }

  # 작성자 구분 — username이 연결된 계정과 같으면 계정주인, 아니면 방문자(@ 제거·소문자로 비교).
  def self.derive_author_kind(username:, owner_username:)
    normalized = username.to_s.delete_prefix("@").downcase
    owner = owner_username.to_s.delete_prefix("@").downcase
    normalized == owner ? "owner" : "visitor"
  end

  # 답변 대상 판정에서 제외된 사유와 시각을 기록한다(GEN-003, PRD 11.3) —
  # AI 호출 없이 건너뜀이며 8.5 표시 상태의 근거가 된다.
  def record_generation_skip!(reason, at: Time.current)
    update!(skip_reason: reason, skip_at: at)
  end

  def reply?
    parent_id.present?
  end

  def owner_reply?
    reply? && author_kind == "owner"
  end
end
