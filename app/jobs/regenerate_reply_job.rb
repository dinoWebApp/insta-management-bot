# frozen_string_literal: true

# 다시 생성 백그라운드 잡(PRD 9.3) — reasoning high 생성이 100초를 넘길 수 있어
# 동기 요청(Cloudflare 504) 대신 큐에서 실행한다(2026-12-13 운영 장애).
# AI 실패는 GEN-010이 서비스 내에서 1회 재시도하고 실패 행으로 기록되므로 잡 재시도는 두지 않는다
# — 실패해도 운영자가 "다시 생성"/"직접 작성"으로 다시 진행할 수 있다.
class RegenerateReplyJob < ApplicationJob
  queue_as :default

  def perform(reply_id)
    reply = InstagramReply.find_by(id: reply_id)
    return if reply.nil?

    result = ReplyGenerations::RegenerateReplyService.new.call(reply: reply)
    Rails.logger.info("[RegenerateReplyJob] reply=#{reply_id} success=#{result.success} reason=#{result.reason}")
  end
end
