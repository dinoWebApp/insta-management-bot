# frozen_string_literal: true

# 운영자 직접 작성 발송(RPL-012) — 임의 댓글에 운영자 문구로 답글 행을 만들고 곧바로 승인해 발송 잡을 부른다.
# 운영자 작성 자체가 승인이므로 approve!를 즉시 호출한다. 활성 답글이 이미 있으면 만들지 않는다(GEN-011).
class ReplyDeliveries::CreateManualReplyService
  def initialize(comment:, text:, setting: BotSetting.current, now: Time.current)
    @comment = comment
    @text = text
    @setting = setting
    @now = now
  end

  def call
    # GEN-011 — 활성 답글(pending·posting·posted)은 댓글 1개에 1개뿐이다.
    if InstagramReply.active.exists?(instagram_comment_id: comment.id)
      return error("이 답글은 이미 발송 흐름에 있습니다")
    end

    reply = InstagramReply.new(
      instagram_comment_id: comment.id,
      text: text,
      mode: setting.mode,   # RPL-003 — 생성 시점 모드를 행에 기록한다
      status: "pending"
    )
    reply.save!
    reply.approve!(at: now)   # 운영자 작성 자체가 승인
    SendRepliesJob.perform_later
    ReplyDeliveries::Result.new(state: :ok, reply: reply)
  rescue ActiveRecord::RecordNotUnique
    # 동시 생성 경합이 유니크 인덱스에 걸린 경우(GEN-011 이중 방어).
    error("이 답글은 이미 발송 흐름에 있습니다")
  end

  private

  attr_reader :comment, :text, :setting, :now

  def error(message)
    ReplyDeliveries::Result.new(state: :error, message: message)
  end
end
