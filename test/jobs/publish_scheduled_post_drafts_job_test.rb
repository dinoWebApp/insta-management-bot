# frozen_string_literal: true

require "test_helper"

# 예약 발행 스캔 잡 검증(PUB-007) — due scheduled만 발행 잡으로 큐잉, 미래는 스킵.
# 외부 API 실호출 없음(PRD 12.6) — 스캔은 조회·큐잉만 한다.
class PublishScheduledPostDraftsJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @drafts = []
  end

  def scheduled_draft!(at)
    draft = PostDraft.create!(description: "예약 초안", images_count: 1, status: "draft")
    draft.update_columns(status: "scheduled", scheduled_at: at)
    @drafts << draft
    draft
  end

  test "due scheduled 초안을 PublishPostDraftJob으로 큐잉한다(PUB-007)" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0) do
      due = scheduled_draft!(1.minute.ago)
      just_now = scheduled_draft!(Time.current)
      scheduled_draft!(1.minute.from_now) # 미래 — 스킵
      scheduled_draft!(nil) # 비정상 행(방어) — due 조건에 안 걸린다

      PublishScheduledPostDraftsJob.perform_now

      enqueued = enqueued_jobs.select { |job| job["job_class"] == "PublishPostDraftJob" }
      assert_equal 2, enqueued.size
      assert enqueued.any? { |job| job["arguments"].first == due.id }
      assert enqueued.any? { |job| job["arguments"].first == just_now.id }
    end
  end

  test "due 행이 없으면 아무 것도 큐잉하지 않는다(상시 호출 무해)" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0) do
      scheduled_draft!(1.hour.from_now)

      assert_no_enqueued_jobs do
        PublishScheduledPostDraftsJob.perform_now
      end
    end
  end

  test "가드 실패(사진 0장) 후 scheduled가 남지 않아 2틱째 재큐잉되지 않는다(CRITICAL-1)" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0)
    draft = scheduled_draft!(1.minute.ago)
    draft.update_columns(images_count: 0) # 사진 0장 — PublishService가 temporary 가드 실패

    # 1틱 — 스캔 큐잉 → 발행 잡 실행(temporary fail! → approved 복귀·예약 해제)
    perform_enqueued_jobs do
      PublishScheduledPostDraftsJob.perform_now
    end

    assert_equal "approved", draft.reload.status
    assert_nil draft.scheduled_at
    assert_equal "temporary", draft.failure_kind

    # 2틱 — approved는 스캔 대상이 아니므로 재큐잉 없음(루프 종료)
    PublishScheduledPostDraftsJob.perform_now

    assert_no_enqueued_jobs only: PublishPostDraftJob
  ensure
    travel_back
  end

  test "스캔이 큐잉할 때 예약 시각을 잡 인자로 넘긴다(WARNING-1 — 취소 경합 방어)" do
    travel_to Time.zone.local(2027, 1, 1, 9, 0, 0)
    draft = scheduled_draft!(1.minute.ago)

    PublishScheduledPostDraftsJob.perform_now

    enqueued = enqueued_jobs.find { |job| job["job_class"] == "PublishPostDraftJob" }
    assert enqueued.present?
    # Time 인자는 Active Job 직렬화 형태로 보관된다 — 역직렬화해 초 단위로 비교한다.
    passed_at = ActiveJob::Arguments.deserialize([ enqueued["arguments"].second ]).first
    assert_equal draft.scheduled_at.to_i, passed_at.to_i
  ensure
    travel_back
  end

  test "잡은 재시도를 두지 않는다(다음 틱이 due 행을 다시 큐잉 — 멱등)" do
    source = File.read(Rails.root.join("app/jobs/publish_scheduled_post_drafts_job.rb"))
    assert_not source.match?(/retry_on/)
  end
end
