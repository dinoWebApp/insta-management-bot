# frozen_string_literal: true

# 답글 문구 수정(RPL-011) — 발송 전 행(pending·hold·failed·rejected·deleted)의 문구를 바꾸고
# 직전 문구는 text_history에 남긴다. posting(발송 중)·posted(이미 공개됨)는 수정 대상이 아니다 —
# 이미 인스타그램에 게시된 문구는 원격 수정이 불가하다(삭제 후 직접 답변으로 대체한다).
# B1 — 수정도 발송 가드를 통과해야 한다(GEN-006 URL·RPL-002 최대 길이): 위반 문구로 고쳐
# 승인·발송되는 경로를 막는다. 승인과 조합하려면 이후 ApproveReplyService를 호출한다.
class ReplyDeliveries::ReviseReplyService
  # DeliverReplyService와 같은 발송 가드 패턴(GEN-006).
  URL_PATTERN = ReplyDeliveries::DeliverReplyService::URL_PATTERN

  EDITABLE_STATUSES = %w[pending hold failed rejected deleted].freeze

  def initialize(reply:, text:, setting: BotSetting.current, now: Time.current)
    @reply = reply
    @text = text
    @setting = setting
    @now = now
  end

  def call
    return error("수정할 수 없는 상태입니다(발송 중·발송 완료 제외)") unless EDITABLE_STATUSES.include?(reply.status)
    return error("URL이 포함된 문구로는 수정할 수 없습니다") if text.match?(URL_PATTERN)
    return error("최대 길이(#{setting.reply_max_length}자)를 넘습니다") if text.length > setting.reply_max_length

    reply.revise_text!(text, at: now)
    ReplyDeliveries::Result.new(state: :ok, reply: reply)
  end

  private

  attr_reader :reply, :text, :setting, :now

  def error(message)
    ReplyDeliveries::Result.new(state: :error, reply: reply, message: message)
  end
end
