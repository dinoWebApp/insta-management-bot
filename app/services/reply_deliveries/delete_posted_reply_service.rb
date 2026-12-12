# frozen_string_literal: true

# 발송 완료 답글 삭제(RPL-013) — 인스타에서 대댓글을 지우고 deleted로 마감한다.
# 삭제 실패 시 상태를 바꾸지 않고 오류를 돌려준다 — posted를 잃지 않게 한다.
class ReplyDeliveries::DeletePostedReplyService
  def initialize(reply:, connection: InstagramConnection.current, client: nil, now: Time.current)
    @reply = reply
    @connection = connection
    @client = client
    @now = now
  end

  def call
    return error("발송 완료된 답글만 삭제할 수 있습니다") unless reply.status == "posted"

    instagram_client.delete_comment(comment_id: reply.instagram_reply_id)
    reply.mark_deleted!(at: now)
    ReplyDeliveries::Result.new(state: :ok, reply: reply)
  rescue Instagram::Error => error
    error("인스타에서 답글을 삭제하지 못했습니다: #{error.message}")
  end

  private

  attr_reader :reply, :connection, :client, :now

  def instagram_client
    @client ||= Instagram::Client.new(access_token: connection.access_token)
  end

  def error(message)
    ReplyDeliveries::Result.new(state: :error, reply: reply, message: message)
  end
end
