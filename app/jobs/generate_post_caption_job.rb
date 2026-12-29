# frozen_string_literal: true

# 캡션 초안 생성 백그라운드 잡 — 게시글 생성(F10) A웨이브.
# reasoning high 생성이 100초를 넘길 수 있어(답글 재생성과 동일 — 2026-12-13 운영 장애)
# 동기 요청 대신 큐에서 실행한다. 상태 전이(draft→generating→draft)를 여기서 마감한다:
# 성공 시 apply_caption!, 실패 시 mark_draft!로 원복해 운영자가 다시 누를 수 있게 한다.
# 재시도는 서비스 내 1회 상한(GEN-010 준용)뿐이고 잡 재시도는 없다 — 실패는 운영자의 재요청 몫.
class GeneratePostCaptionJob < ApplicationJob
  queue_as :default

  def perform(draft_id)
    draft = PostDraft.find_by(id: draft_id)
    return if draft.nil?

    result = PostDrafts::GenerateCaptionService.new(draft: draft).call
    if result.ok?
      draft.apply_caption!(result.caption)
      Rails.logger.info("[GeneratePostCaptionJob] draft=#{draft_id} success=true")
    else
      draft.mark_draft! # generating → draft 원복 — 실패는 발행 실패가 아니다(PUB-004 제외)
      Rails.logger.warn("[GeneratePostCaptionJob] draft=#{draft_id} success=false reason=#{result.message}")
    end
  end
end
