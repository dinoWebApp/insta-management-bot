# frozen_string_literal: true

require "test_helper"

# 답글 문구 수정(RPL-011) — 직전 문구는 text_history로 남긴다.
class ReplyDeliveries::ReviseReplyServiceTest < ActiveSupport::TestCase
  setup do
    @post = CollectionTestData.create_post!
    @comment = CollectionTestData.create_comment!(post: @post)
    @reply = InstagramReply.create!(
      instagram_comment: @comment, text: "첫 문구", mode: "approval", status: "pending"
    )
  end

  test "pending 문구 수정 — text를 바꾸고 직전 문구를 이력에 남긴다" do
    # RPL-011 — 이력 보존
    travel_to Time.current do
      result = ReplyDeliveries::ReviseReplyService.new(reply: @reply, text: "고친 문구").call

      assert result.ok?
      assert_equal "고친 문구", @reply.reload.text
      entry = @reply.text_history.last
      assert_equal "첫 문구", entry["text"]
      assert_equal Time.current, entry["at"]
    end
  end

  test "pending이 아닌 행은 수정할 수 없다" do
    # RPL-011 — posting·posted 보호
    @reply.update!(status: "posting")

    result = ReplyDeliveries::ReviseReplyService.new(reply: @reply, text: "고친 문구").call

    assert result.state == :error
    assert_equal "첫 문구", @reply.reload.text
    assert_empty Array(@reply.text_history)
  end

  test "보류·실패·거절·삭제 행도 문구를 고칠 수 있다(발송 전 상태 — RPL-011)" do
    # 운영자 직접 수정 확대(2026-12-12) — posted만 아니면 이력을 남기며 고칠 수 있다
    %w[hold failed rejected deleted].each do |status|
      reply = InstagramReply.create!(
        instagram_comment: @comment, text: "이전 문구", mode: "approval", status: status
      )

      result = ReplyDeliveries::ReviseReplyService.new(reply: reply, text: "고친 문구").call

      assert result.ok?, "#{status} 행에서 수정이 실패했다: #{result.message}"
      assert_equal "고친 문구", reply.reload.text
      assert_equal "이전 문구", Array(reply.text_history).last["text"]
      reply.destroy
    end
  end

  test "posted 행은 수정할 수 없다(이미 공개된 문구 — 삭제 후 직접 답변으로 대체)" do
    @reply.update!(status: "posted")

    result = ReplyDeliveries::ReviseReplyService.new(reply: @reply, text: "고친 문구").call

    assert result.state == :error
    assert_equal "첫 문구", @reply.reload.text
  end
end
