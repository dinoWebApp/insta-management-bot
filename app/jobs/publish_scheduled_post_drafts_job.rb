# frozen_string_literal: true

# 예약 발행 스캔 잡(PUB-007) — 매분 실행되어 예약 시각이 지난 scheduled 초안을
# 기존 PublishPostDraftJob(발행 체인·오류 3분류 전부 재사용)으로 큐잉한다.
# 인스타 API에 예약 파라미터가 없어 시각 보관→시각에 발행하는 방식이다.
# 스캔 자체는 조회·큐잉만 하고 외부 API를 호출하지 않는다. 잡 재시도는 두지 않는다 —
# 이번 틱에 큐잉 실패해도 다음 틱이 due 행을 다시 찾아 큐잉한다(멱등 — 발행은 CAS).
class PublishScheduledPostDraftsJob < ApplicationJob
  queue_as :default

  def perform
    PostDraft.where(status: "scheduled").where(scheduled_at: ..Time.current).find_each do |draft|
      # 큐잉 시점의 예약 시각을 함께 넘긴다 — 실행 시 취소·변경됐으면 잡이 건너뛴다(WARNING-1).
      PublishPostDraftJob.perform_later(draft.id, draft.scheduled_at)
    end
  end
end
