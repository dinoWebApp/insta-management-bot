# frozen_string_literal: true

# 게시글 발행 백그라운드 잡(F10). 승인된 초안을 큐에서 발행한다 — 폴링이 최대 2분 걸릴 수
# 있어 동기 요청이 아닌 잡으로 처리한다(다시 생성 504 교훈 준용).
# 잡 재시도는 두지 않는다(GEN-010 준용) — 일시 오류는 초안이 approved로 복귀하고
# 운영자가 [다시 발행]으로 다시 큐잉한다(PUB-004).
class PublishPostDraftJob < ApplicationJob
  queue_as :default

  def perform(draft_id)
    draft = PostDraft.find_by(id: draft_id)
    return if draft.nil?

    result = PostDrafts::PublishService.new(draft: draft).call
    if result.ok?
      Rails.logger.info("[PublishPostDraftJob] draft=#{draft_id} published")
    else
      # 사유(failure_message)만 기록한다 — 응답 본문·토큰은 출력하지 않는다(SEC-004).
      Rails.logger.warn("[PublishPostDraftJob] draft=#{draft_id} failed — #{draft.failure_message}")
    end
  end
end
