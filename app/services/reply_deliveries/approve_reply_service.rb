# frozen_string_literal: true

# 승인 모드 답글 승인(RPL-001) — pending + approval 모드 행만 승인하고 발송 잡을 부른다.
# 승인은 기록만 남기고 status는 pending 유지 — 발송은 SendRepliesJob이 posting으로 넘긴다.
class ReplyDeliveries::ApproveReplyService
  def initialize(reply:, now: Time.current)
    @reply = reply
    @now = now
  end

  def call
    return error("보류 중인 답글만 승인할 수 있습니다") unless reply.status == "pending"
    return error("승인 모드로 생성된 답글만 승인할 수 있습니다") unless reply.mode == "approval"

    reply.approve!(at: now)
    SendRepliesJob.perform_later
    ReplyDeliveries::Result.new(state: :ok, reply: reply)
  end

  private

  attr_reader :reply, :now

  def error(message)
    ReplyDeliveries::Result.new(state: :error, reply: reply, message: message)
  end
end
