# frozen_string_literal: true

# 답글 생성 잡 — F5(PRD 7장 F5 구현 방식). 수집 주기 성공 완료 직후 큐잉되고(3-S 결선),
# 봇이 꺼져 있으면 생성하지 않는다(GEN-001 전제).
# retry_on 없음 — AI 재시도(1회, GEN-010·012)는 GenerateReplyService 내부에서 하고,
# 잡 단위 실패는 다음 수집 주기가 다시 시도한다(수집 주기 잡과 같은 상한 원칙).
class GenerateRepliesJob < ApplicationJob
  queue_as :default

  def perform
    setting = BotSetting.current
    return unless setting&.enabled? # 봇 꺼짐 — 생성 안 함(GEN-001)

    ReplyGenerations::GenerateReplyService.new(setting: setting).call
    enqueue_send_replies(setting)
  end

  private

  # 생성 완료 뒤 자동 모드이고 발송 대상 pending이 있을 때만 발송 잡을 큐잉한다(RPL-001·002).
  # 승인(approval) 모드는 큐잉하지 않는다 — 운영자 승인(ApproveReplyService)이 발송을 트리거한다.
  def enqueue_send_replies(setting)
    return unless setting.mode == "auto"
    return unless InstagramReply.where(status: "pending").exists?

    SendRepliesJob.perform_later
  end
end
