# frozen_string_literal: true

require "test_helper"

# 승인 모드 답글 승인(RPL-001).
class ReplyDeliveries::ApproveReplyServiceTest < ActiveJob::TestCase
  setup do
    @post = CollectionTestData.create_post!
    @comment = CollectionTestData.create_comment!(post: @post)
  end

  def create_reply_row!(mode: "approval", status: "pending")
    InstagramReply.create!(instagram_comment: @comment, text: "답변", mode: mode, status: status)
  end

  test "승인 모드 pending — 승인 기록을 남기고 발송 잡을 큐에 넣는다" do
    # RPL-001 — 승인한 답글만 발송 대상. status는 pending 유지(발송은 잡이 posting으로 넘긴다)
    reply = create_reply_row!
    travel_to Time.current do
      assert_enqueued_with(job: SendRepliesJob) do
        result = ReplyDeliveries::ApproveReplyService.new(reply: reply).call

        assert result.ok?
      end
      assert_equal Time.current, reply.reload.approved_at
      assert_equal "pending", reply.status
    end
  end

  test "자동 모드 행은 승인할 수 없다" do
    # RPL-002 — auto는 승인 절차 없이 발송 대상
    reply = create_reply_row!(mode: "auto")

    result = ReplyDeliveries::ApproveReplyService.new(reply: reply).call

    assert result.state == :error
    assert_nil reply.reload.approved_at
  end

  test "이미 발송 완료된 행은 재승인할 수 없다" do
    # RPL-001 예외 — posted 재승인 불가, 잡도 큐잉하지 않는다
    reply = create_reply_row!(status: "posted")

    assert_no_enqueued_jobs only: SendRepliesJob do
      result = ReplyDeliveries::ApproveReplyService.new(reply: reply).call

      assert result.state == :error
    end
  end
end
