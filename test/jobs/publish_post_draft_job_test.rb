# frozen_string_literal: true

require "test_helper"

# 게시글 발행 잡 검증(F10). 잡 재시도 없음 — 성공·실패·대상 없음 3경로(PRD 12.6 스텁 검증).
class PublishPostDraftJobTest < ActiveSupport::TestCase
  include ConnectionTestData
  include ActiveJob::TestHelper

  setup do
    create_connection!
    stub_instagram_media_status(creation_id: "child-1", codes: [ "FINISHED" ])
    stub_instagram_media_publish(account_id: ConnectionTestData::ACCOUNT_ID)
  end

  test "성공 — draft가 published로 전환된다(PUB-002)" do
    draft = approved_draft!(images_count: 1)
    stub_instagram_media_container(account_id: ConnectionTestData::ACCOUNT_ID, ids: [ "child-1" ])

    perform_enqueued_jobs do
      PublishPostDraftJob.perform_later(draft.id)
    end

    assert_equal "published", draft.reload.status
    assert_not_nil draft.published_at
  end

  test "일시 오류 — fail! 기록만 하고 잡은 예외를 올리지 않는다" do
    draft = approved_draft!(images_count: 1)
    stub_instagram_publish_error(account_id: ConnectionTestData::ACCOUNT_ID, code: 2, status: 500)
    # (오류 스텁은 컨테이너 생성 단계에서 걸린다 — 잡이 예외를 올리지 않는지만 확인)

    assert_nothing_raised do
      perform_enqueued_jobs do
        PublishPostDraftJob.perform_later(draft.id)
      end
    end

    assert_equal "approved", draft.reload.status
    assert_equal "temporary", draft.failure_kind
  end

  test "없는 draft id는 조용히 종료한다" do
    assert_nothing_raised do
      perform_enqueued_jobs do
        PublishPostDraftJob.perform_later(999_999)
      end
    end
  end

  test "잡은 재시도를 두지 않는다(PUB-004 — 운영자 [다시 발행])" do
    # retry_on 매크로를 쓰지 않았음을 소스로 확인한다(재시도 상한 규약).
    source = File.read(Rails.root.join("app/jobs/publish_post_draft_job.rb"))
    assert_not source.match?(/retry_on/)
  end

  private

  def approved_draft!(images_count:)
    draft = PostDraft.create!(description: "사진 설명", images_count: images_count, status: "draft")
    draft.approve!
    draft
  end
end
