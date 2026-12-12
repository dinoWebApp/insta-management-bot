# frozen_string_literal: true

# 직전 1시간 발송 수 — 시간당 상한 판정용(RPL-006).
class ReplyDeliveries::HourlySentCountQuery
  def initialize(now: Time.current)
    @now = now
  end

  def call
    InstagramReply.where(status: "posted")
                  .where(posted_at: (now - 1.hour)..)
                  .count
  end

  private

  attr_reader :now
end
