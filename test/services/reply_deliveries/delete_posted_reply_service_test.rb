# frozen_string_literal: true

require "test_helper"

# 발송 완료 답글 삭제(RPL-013).
class ReplyDeliveries::DeletePostedReplyServiceTest < ActiveSupport::TestCase
  setup do
    @connection = create_connection!
    @post = CollectionTestData.create_post!
    @comment = CollectionTestData.create_comment!(post: @post)
    @reply = InstagramReply.create!(
      instagram_comment: @comment, text: "답변", mode: "auto", status: "posted",
      instagram_reply_id: "ig-reply-9", posted_at: 1.hour.ago
    )
  end

  def fake_client(error: nil)
    FakeDeleteClient.new(error: error)
  end

  test "posted 답글 삭제 — 인스타 DELETE 호출 후 deleted로 마감" do
    # RPL-013 — 삭제는 답글 id로 요청한다
    client = fake_client

    travel_to Time.current do
      result = ReplyDeliveries::DeletePostedReplyService.new(
        reply: @reply, connection: @connection, client: client
      ).call

      assert result.ok?
      assert_equal [ "ig-reply-9" ], client.deleted_comment_ids
      assert_equal Time.current, @reply.reload.updated_at
      assert_equal "deleted", @reply.status
    end
  end

  test "posted가 아닌 행은 삭제하지 않는다 — 클라이언트 호출 없음" do
    # RPL-013 예외 — posted를 잃지 않게 한다
    @reply.update!(status: "failed", failure_kind: "temporary")
    client = fake_client

    result = ReplyDeliveries::DeletePostedReplyService.new(
      reply: @reply, connection: @connection, client: client
    ).call

    assert result.state == :error
    assert_equal [], client.deleted_comment_ids
    assert_equal "failed", @reply.reload.status
  end

  test "삭제 실패 — 상태를 바꾸지 않고 오류를 돌려준다" do
    # RPL-013 — posted 보존
    client = fake_client(error: Instagram::ApiError.new("삭제 실패", code: 999))

    result = ReplyDeliveries::DeletePostedReplyService.new(
      reply: @reply, connection: @connection, client: client
    ).call

    assert result.state == :error
    assert_equal "posted", @reply.reload.status
  end

  # 외부 호출 없이 쓰는 가짜 클라이언트(PRD 12.6).
  class FakeDeleteClient
    attr_reader :deleted_comment_ids

    def initialize(error:)
      @error = error
      @deleted_comment_ids = []
    end

    def delete_comment(comment_id:)
      raise @error if @error

      @deleted_comment_ids << comment_id
      { "success" => true }
    end
  end
end
