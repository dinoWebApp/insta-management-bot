# frozen_string_literal: true

require "test_helper"

# 답글 거절(RPL-001·011) — 행은 이력으로 남긴다.
class ReplyDeliveries::RejectReplyServiceTest < ActiveSupport::TestCase
  setup do
    @post = CollectionTestData.create_post!
    @comment = CollectionTestData.create_comment!(post: @post)
    @reply = InstagramReply.create!(
      instagram_comment: @comment, text: "답변", mode: "approval", status: "pending"
    )
  end

  test "거절 사유 4종 — pending 행을 사유와 함께 rejected로 마감한다" do
    # RPL-011 — 사유 상수 4종
    ReplyDeliveries::RejectReplyService::REJECT_REASONS.each_key do |reason|
      reply = InstagramReply.create!(
        instagram_comment: CollectionTestData.create_comment!(post: @post),
        text: "답변", mode: "approval", status: "pending"
      )

      result = ReplyDeliveries::RejectReplyService.new(reply: reply, reason: reason).call

      assert result.ok?, "사유 #{reason} 처리 실패"
      assert_equal "rejected", reply.reload.status
      assert_equal reason, reply.rejected_reason
    end
    # 행은 지워지지 않는다(RPL-011 — 이력 보존)
    assert @reply.reload.present?
  end

  test "알 수 없는 사유는 거절하지 않는다" do
    # RPL-011 예외
    result = ReplyDeliveries::RejectReplyService.new(reply: @reply, reason: "unknown").call

    assert result.state == :error
    assert_equal "pending", @reply.reload.status
  end

  test "pending이 아닌 행은 거절할 수 없다" do
    # RPL-011 — posted 행 보호
    @reply.update!(status: "posted")

    result = ReplyDeliveries::RejectReplyService.new(reply: @reply, reason: "other").call

    assert result.state == :error
    assert_equal "posted", @reply.reload.status
  end
end
