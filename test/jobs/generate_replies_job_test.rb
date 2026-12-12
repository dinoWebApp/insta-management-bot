# frozen_string_literal: true

require "test_helper"

# 답글 생성 잡 테스트 — F5(GEN-001·RPL-001). Active Job 테스트 헬퍼로 큐잉을 검증한다.
# 잡 단위 단언은 봇 꺼짐·approval 큐잉 금지까지만 — auto 큐잉 결선은 3-S에서 한다(브리핑).
# minitest/mock이 없으므로 서비스 싱글턴 메서드를 임시 교체한다(프로젝트 관례).
class GenerateRepliesJobTest < ActiveJob::TestCase
  def setup
    @setting = BotSetting.current
  end

  def with_fake_service(new_impl)
    original = ReplyGenerations::GenerateReplyService.method(:new)
    ReplyGenerations::GenerateReplyService.define_singleton_method(:new, new_impl)
    yield
  ensure
    ReplyGenerations::GenerateReplyService.define_singleton_method(:new, original)
  end

  # call 기록용 가짜 서비스 — minitest/mock이 없어 직접 만든다(프로젝트 관례).
  RecordingService = Struct.new(:calls) do
    def call
      calls << :called
      ReplyGenerations::Result.new(generated: 0, held: 0, skipped: 0, failed: 0, skip_counts: {})
    end
  end

  test "봇이 꺼져 있으면 서비스를 호출하지 않고 즉시 종료한다(GEN-001)" do
    # GEN-001 — 봇 꺼진 동안은 생성하지 않는다. 발송 잡 큐잉도 없다
    @setting.update!(enabled: false)
    service = RecordingService.new([])
    with_fake_service(->(*) { service }) do
      GenerateRepliesJob.perform_now
    end

    assert_empty service.calls
    assert_empty enqueued_jobs.select { |job| job[:job].to_s == "SendRepliesJob" }
  end

  test "봇이 켜져 있으면 생성 서비스를 실행한다" do
    # F5 — 수집 주기 뒤 잡이 서비스를 실행한다
    @setting.update!(enabled: true, mode: "approval")
    service = RecordingService.new([])
    with_fake_service(->(*) { service }) do
      GenerateRepliesJob.perform_now
    end

    assert_equal [ :called ], service.calls
  end

  test "approval 모드면 발송 잡을 큐잉하지 않는다(RPL-001)" do
    # RPL-001 — 승인 모드는 승인한 답글만 발송. 생성 성공으로 pending이 있어도 잡이 큐잉하지 않는다
    @setting.update!(enabled: true, mode: "approval")
    post = CollectionTestData.create_post!
    comment = CollectionTestData.create_comment!(post: post, commented_at: 1.minute.ago, collected_with_bot_on: true)
    InstagramReply.create!(instagram_comment: comment, text: "승인 대기 답글", mode: "approval", status: "pending")
    with_fake_service(->(*) { RecordingService.new([]) }) do
      GenerateRepliesJob.perform_now
    end

    assert_empty enqueued_jobs.select { |job| job[:job].to_s == "SendRepliesJob" }
  end
end
