# frozen_string_literal: true

# 답글 발송 잡(F6·RPL) — 승인된 pending과 auto 모드 pending, 재시도 중인 posting을 생성 순으로 발송한다.
# 상한(RPL-006) · 간격(RPL-005) · 재시도 전 게시 확인(RPL-008) · 일시 오류 5분 간격 최대 2회 재시도(RPL-009)
# · 계정 제한 즉시 중단(RPL-010)을 잡 한 곳에서 관리한다.
class SendRepliesJob < ApplicationJob
  queue_as :default

  # 일시 오류·한도만 재시도한다(RPL-012·GEN-012) — 최초 1회 + 재시도 2회, 5분 간격(RPL-009).
  retry_on Instagram::TransientError, Instagram::RateLimitError,
           wait: 5.minutes, attempts: 3 do |job, _error|
    job.close_posting_rows!("일시 오류 재시도 한도를 넘겼습니다")   # '발송 중'이 남지 않게 마감한다
  end

  # 발송 간격 범위(초) — RPL-005.
  SEND_INTERVAL_RANGE = 10..40

  def perform
    setting = BotSetting.current
    connection = InstagramConnection.current
    # ACC-005 — 연결이 없거나 끊겼으면 발송하지 않는다(서비스의 이중 방어와 별개의 입구 가드).
    return if connection.nil? || connection.computed_status == "error"

    temporary_reply_ids = []
    sent_in_run = 0
    send_targets(setting.hourly_send_limit).each_with_index do |reply, index|
      # RPL-006 — 겹치는 실행이 상한을 합산 초과하지 않게 발송 직전마다 remaining을 재계산한다.
      # 0 이하면 이 실행은 그대로 마친다(초과분은 다음 트리거에 이어서).
      remaining = setting.hourly_send_limit - ReplyDeliveries::HourlySentCountQuery.new(now: Time.current).call
      break if remaining <= 0

      # RPL-005 — 성공 발송 사이에만 10~40초 간격을 둔다(첫 건과 실패·임시 뒤에는 대기하지 않는다).
      sleep(rand(SEND_INTERVAL_RANGE)) if index.positive? && sent_in_run.positive?
      result = deliver(reply, setting: setting, retry_attempt: executions > 1)
      if result.temporary?
        temporary_reply_ids << reply.id
      elsif result.ok?
        sent_in_run += 1
      end
      # C2 — 봇 정지로 이어진 실패(auth·account_restricted)면 같은 배치의 남은 발송을 즉시 멈춘다(RPL-010·12.2).
      break if result.state == :stopped
    end

    confirm_posted!(temporary_reply_ids)   # RPL-008 — 재시도 전 실제 게시 여부 확인
    if temporary_reply_ids.present?
      raise Instagram::TransientError, "발송 확인 필요 — 일시 오류"   # 5분 뒤 재시도(RPL-009)
    end
  rescue Instagram::TransientError, Instagram::RateLimitError
    raise   # 5분 뒤 재시도(RPL-009) — posting 행은 재실행 때 재처리한다
  rescue StandardError => error
    Rails.error.report(error, handled: true, severity: :error)
    close_posting_rows!("발송 중 오류 — 상세는 로그")   # 분류 밖 오류로 '발송 중'이 남지 않게 한다
  end

  # retry_on 시도 소진·분류 밖 오류 뒤 posting 잔여 행을 실패로 마감한다.
  # 마감 전에 게시 확인(RPL-008)을 한 번 더 돌려 실게시 행은 posted로 저장한다(C1 — 학습 오염 방지).
  def close_posting_rows!(message)
    InstagramReply.where(status: "posting").find_each do |reply|
      confirmed = ReplyDeliveries::DeliverReplyService.new(reply: reply).confirm_posted!
      next if confirmed

      reply.mark_failed!(kind: "temporary", message: message)
    end
  end

  private

  # 대상: auto 모드 pending(RPL-002) 또는 승인된 pending·posting(RPL-001) — 생성 시각 순.
  # posting 포함은 재시도 실행이 이전 실행의 미확정 행부터 이어가게 한다(RPL-008).
  def send_targets(cap)
    InstagramReply.where(status: %w[pending posting])
                  .where("mode = 'auto' OR approved_at IS NOT NULL")
                  .order(:created_at, :id)
                  .limit(cap)
  end

  def deliver(reply, setting:, retry_attempt:)
    return skipped_result(reply) unless claim!(reply, at: Time.current)

    reply.reload   # update_all은 메모리 객체를 갱신하지 않는다 — posting 상태·updated_at(게시 확인 기준)을 반영한다
    # connection을 넘기지 않는다(W1) — 서비스가 답글마다 현재 연결을 다시 읽어 토큰 교체를 흡수한다(ACC-007).
    ReplyDeliveries::DeliverReplyService.new(
      reply: reply, setting: setting, retry_attempt: retry_attempt
    ).call
  end

  # B2 — 점유는 원자 조건부 UPDATE(CAS)다(12.3: 동시·재시도 어느 경우에도 2회 게시 금지).
  # 0이면 다른 실행이 이미 가져갔거나 상태가 바뀐 것 — 그 행은 건너뛴다.
  def claim!(reply, at:)
    return true if reply.status == "posting"   # 재시도 재처리 — 서비스가 게시 확인을 먼저 한다(RPL-008)

    InstagramReply.where(id: reply.id, status: "pending")
                  .update_all(status: "posting", updated_at: at) == 1
  end

  # RPL-008 — 미확정 temporary 행의 실제 게시를 확인해 게시분은 posted로 마감한다.
  # 못 찾은 행만 재시도 대상으로 남긴다(retry_on 트리거용).
  def confirm_posted!(reply_ids)
    reply_ids.reject! do |reply_id|
      reply = InstagramReply.find_by(id: reply_id)
      next false unless reply&.status == "posting"

      ReplyDeliveries::DeliverReplyService.new(reply: reply).confirm_posted!.present?
    end
  end

  def skipped_result(reply)
    ReplyDeliveries::Result.new(state: :skipped, reply: reply, message: "다른 실행이 점유했습니다 — 건너뜀")
  end
end
