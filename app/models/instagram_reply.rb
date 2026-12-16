# frozen_string_literal: true

# 봇 답글 — 생성 1회 = 1행, 상태 전이로 이력을 보존한다(PRD 11.3·8.4).
# 활성 답글(pending·posting·posted)은 댓글 1개에 1개뿐이다(GEN-011 — 부분 유니크 인덱스).
# 거절·보류·실패·삭제는 행을 지우지 않고 이력으로 남긴다(RPL-011).
class InstagramReply < ApplicationRecord
  STATUS = %w[pending posting posted failed hold rejected deleted].freeze
  FAILURE_KINDS = %w[target_gone account_restricted auth temporary unknown].freeze
  MODES = %w[auto approval].freeze

  belongs_to :instagram_comment

  validates :instagram_comment_id, :text, :mode, presence: true
  validates :status, presence: true, inclusion: { in: STATUS }
  validates :mode, inclusion: { in: MODES }
  validates :failure_kind, inclusion: { in: FAILURE_KINDS }, allow_nil: true

  # 활성 답글 — 발송 흐름에 있는 상태만(GEN-011)
  scope :active, -> { where(status: %w[pending posting posted]) }

  serialize :text_history, type: Array, coder: JSON

  # pending → posting (발송 잡이 점유 — RPL-007: 성공 응답 전까지 posted로 바꾸지 않는다)
  def mark_posting!(at: Time.current)
    update!(status: "posting", updated_at: at)
  end

  # posting → posted — 성공 응답의 답글 id와 시각을 확인한 뒤에만 기록한다(RPL-007).
  def mark_posted!(instagram_reply_id:, posted_at: Time.current)
    update!(status: "posted", instagram_reply_id: instagram_reply_id, posted_at: posted_at)
  end

  # → failed — 같은 행에서 mark_posting!으로 재시도 복귀 가능하다(11.3 상태 선도).
  def mark_failed!(kind:, message: nil, at: Time.current)
    raise ArgumentError, "알 수 없는 실패 분류: #{kind.inspect}" unless FAILURE_KINDS.include?(kind.to_s)

    update!(status: "failed", failure_kind: kind.to_s, failure_message: message, updated_at: at)
  end

  # pending → hold — 보류 사유를 기록한다(GEN-004). 다시 생성은 새 pending 행(11.3).
  def mark_hold!(reason:, at: Time.current)
    update!(status: "hold", hold_reason: reason, updated_at: at)
  end

  # pending → rejected — 거절 사유를 기록한다(RPL-011).
  def mark_rejected!(reason:, at: Time.current)
    update!(status: "rejected", rejected_reason: reason, updated_at: at)
  end

  # posted → deleted — 발송 완료 답글 삭제 기록(RPL-013).
  def mark_deleted!(at: Time.current)
    update!(status: "deleted", updated_at: at)
  end

  # 승인 — 기록만 남기고 status는 pending 유지. 발송 잡이 posting으로 넘긴다(RPL-001).
  def approve!(at: Time.current)
    update!(approved_at: at, updated_at: at)
  end

  # 발송 대기 — 승인했지만 시간당 상한(RPL-006) 대기로 아직 발송되지 않은 상태(9.3).
  # "씹힘"과 "대기 중"을 화면에서 구분하게 한다(2026-12-13 운영 실측).
  def send_waiting?
    status == "pending" && approved_at.present?
  end

  scope :send_waiting, -> { where(status: "pending").where.not(approved_at: nil) }

  # 문구 수정 — 직전 문구를 text_history에 push한 뒤 갱신한다(RPL-011).
  def revise_text!(text, at: Time.current)
    history = Array(text_history) + [ { "text" => self.text, "at" => at } ]
    update!(text: text, text_history: history)
  end
end
