# frozen_string_literal: true

# 게시글 발행 백그라운드 잡(F10). 승인된 초안을 큐에서 발행한다 — 폴링이 최대 2분 걸릴 수
# 있어 동기 요청이 아닌 잡으로 처리한다(다시 생성 504 교훈 준용).
# 잡 재시도는 두지 않는다(GEN-010 준용) — 일시 오류는 초안이 approved로 복귀하고
# 운영자가 [다시 발행]으로 다시 큐잉한다(PUB-004).
#
# expected_scheduled_at(WARNING-1) — 예약 스캔 잡이 큐잉 시점의 scheduled_at을 넘긴다.
# 실행 시 운영자가 예약을 취소·변경했거나 이미 발행이 시작됐으면(상태·시각 불일치)
# 발행을 건너뛴다 — "예약은 취소 가능" 개입이 이미 큐잉된 잡에 무시되지 않게 한다.
# nil(수동 [지금 발행] 경로)은 검사 없이 발행한다. 시각 비교는 초(to_i) 정규화.
class PublishPostDraftJob < ApplicationJob
  queue_as :default

  def perform(draft_id, expected_scheduled_at = nil)
    draft = PostDraft.find_by(id: draft_id)
    return if draft.nil?

    if expected_scheduled_at.present? && stale_reservation?(draft, expected_scheduled_at)
      Rails.logger.info("[PublishPostDraftJob] draft=#{draft_id} skipped — 예약이 취소·변경되어 발행하지 않는다")
      return
    end

    result = PostDrafts::PublishService.new(draft: draft).call
    if result.ok?
      Rails.logger.info("[PublishPostDraftJob] draft=#{draft_id} published")
    else
      # 사유(failure_message)만 기록한다 — 응답 본문·토큰은 출력하지 않는다(SEC-004).
      Rails.logger.warn("[PublishPostDraftJob] draft=#{draft_id} failed — #{draft.failure_message}")
    end
  end

  private

  # 큐잉 이후 예약이 바뀌었는가 — scheduled이 아니거나(취소·발행 시작) 예약 시각이
  # 다르면(변경) 참. DB 복귀값과 Active Job 역직렬화 시각을 초 단위로 비교한다.
  def stale_reservation?(draft, expected_scheduled_at)
    draft.reload
    draft.status != "scheduled" || draft.scheduled_at.to_i != expected_scheduled_at.to_i
  end
end
