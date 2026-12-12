# frozen_string_literal: true

require "test_helper"

# 운영자 직접 작성 발송(RPL-012) — 곧바로 승인해 발송 잡을 부른다.
class ReplyDeliveries::CreateManualReplyServiceTest < ActiveJob::TestCase
  setup do
    @post = CollectionTestData.create_post!
    @comment = CollectionTestData.create_comment!(post: @post)
    @setting = BotSetting.current
  end

  test "직접 작성 — 행을 만들고 즉시 승인해 발송 잡을 큐에 넣는다" do
    # RPL-012 — 운영자 작성 자체가 승인. mode는 설정의 현재 모드를 기록(RPL-003)
    @setting.update!(mode: "approval")

    travel_to Time.current do
      assert_enqueued_with(job: SendRepliesJob) do
        result = ReplyDeliveries::CreateManualReplyService.new(comment: @comment, text: "직접 답변").call

        assert result.ok?
        @reply = result.reply
      end

      assert_equal "직접 답변", @reply.reload.text
      assert_equal "approval", @reply.mode
      assert_equal "pending", @reply.status
      assert_equal Time.current, @reply.approved_at
    end
  end

  test "활성 답글이 이미 있는 댓글에는 만들지 않는다" do
    # GEN-011 — 댓글 1개에 활성 답글 1개. 잡도 큐잉하지 않는다
    InstagramReply.create!(
      instagram_comment: @comment, text: "기존 답변", mode: "auto", status: "posted"
    )

    assert_no_enqueued_jobs only: SendRepliesJob do
      result = ReplyDeliveries::CreateManualReplyService.new(comment: @comment, text: "직접 답변").call

      assert result.state == :error
    end
    assert_equal 1, InstagramReply.where(instagram_comment_id: @comment.id).count
  end

  test "거절·실패 등 비활성 이력만 있는 댓글은 다시 만들 수 있다" do
    # GEN-011·RPL-011 — 비활성 상태는 흐름 밖 이력
    InstagramReply.create!(
      instagram_comment: @comment, text: "거절된 답변", mode: "approval",
      status: "rejected", rejected_reason: "tone_mismatch"
    )

    result = ReplyDeliveries::CreateManualReplyService.new(comment: @comment, text: "직접 답변").call

    assert result.ok?
  end
end
