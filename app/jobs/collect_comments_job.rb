# frozen_string_literal: true

# 댓글 수집 주기 잡 — 운영 주기 작업이 매분 큐에 넣고, 잡이 실행할 시점인지 판정한다(PRD F4).
# 재시도하지 않는다 — 다음 주기가 다시 시도하고 멈춤·백오프가 상한이다(COL-004·COL-009, PRD 10.3).
class CollectCommentsJob < ApplicationJob
  queue_as :default

  def perform
    result = CommentCollections::RunCycleService.new.call
    CheckInstagramConnectionJob.perform_later if result.outcome == "failed" && result.failure_pause   # COL-009
  end
end
