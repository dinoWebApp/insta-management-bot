# frozen_string_literal: true

# 답글 거절(RPL-001·011) — pending 행을 거절 사유와 함께 마감한다.
# 행은 지우지 않고 이력으로 남긴다 — 새 답글은 새 pending 행(11.3).
class ReplyDeliveries::RejectReplyService
  # 화면(4단계)이 고르는 거절 사유 — 한국어 라벨은 ko.yml이 아니라 여기서 관리한다(도메인 상수).
  REJECT_REASONS = {
    "tone_mismatch" => "말투 불일치",
    "inappropriate" => "내용 부적절",
    "manual_answer" => "직접 답변",
    "other" => "기타"
  }.freeze

  def initialize(reply:, reason:, now: Time.current)
    @reply = reply
    @reason = reason
    @now = now
  end

  def call
    return error("보류 중인 답글만 거절할 수 있습니다") unless reply.status == "pending"
    return error("알 수 없는 거절 사유입니다") unless REJECT_REASONS.key?(reason)

    reply.mark_rejected!(reason: reason, at: now)
    ReplyDeliveries::Result.new(state: :ok, reply: reply)
  end

  private

  attr_reader :reply, :reason, :now

  def error(message)
    ReplyDeliveries::Result.new(state: :error, reply: reply, message: message)
  end
end
