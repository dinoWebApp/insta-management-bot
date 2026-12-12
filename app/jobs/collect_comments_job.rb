# frozen_string_literal: true

# 댓글 수집 주기 잡 — 운영 주기 작업이 매분 큐에 넣고, 잡이 실행할 시점인지 판정한다(PRD F4).
# 재시도하지 않는다 — 다음 주기가 다시 시도하고 멈춤·백오프가 상한이다(COL-004·COL-009, PRD 10.3).
class CollectCommentsJob < ApplicationJob
  queue_as :default

  def perform
    result = CommentCollections::RunCycleService.new.call
    CheckInstagramConnectionJob.perform_later if result.outcome == "failed" && result.failure_pause   # COL-009
    generate_replies(result)   # 3-S 잡 체인 — 수집 주기 성공 완료 뒤 답글 생성
  end

  private

  # 주기가 실행·생략으로 완료됐고 봇이 켜져 있으면 답글 생성 잡을 큐잉한다(F5·GEN-001).
  # 실패(failed·broken)와 한도 정지(paused) 뒤에는 생성하지 않는다 — 다음 성공 주기가 트리거한다.
  def generate_replies(result)
    return unless %w[ran skipped].include?(result.outcome)
    return unless BotSetting.current&.enabled?

    GenerateRepliesJob.perform_later
  end
end
