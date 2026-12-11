# frozen_string_literal: true

class VerifyConnectionJob < ApplicationJob
  queue_as :default
  # 일시 오류만 30초 뒤 1회 재시도(총 2회)하고, 그래도 실패하면 검사 기록을 실패로 남긴다(10.3 상한).
  retry_on Instagram::TransientError, wait: 30.seconds, attempts: 2 do |job, _error|
    job.record_transient_failure
  end

  def perform(check_id)
    check = InstagramConnectionCheck.find_by(id: check_id)
    return unless check   # 멱등 — 없는 검사는 건너뛴다

    InstagramConnections::VerifyService.new(check: check).call
    LearnToneJob.perform_later if check.reload.state == "passed"   # 연결 검사 통과 직후 1회 학습(LRN-006)
  rescue ActiveRecord::RecordNotFound, ActiveJob::DeserializationError
    nil   # 검사 중에 연결을 해제해 검사 기록이 지워진 경우 — 연결을 만들지 않고 끝낸다
  rescue Instagram::TransientError
    raise   # 일시 오류만 상한 있게 재시도한다(retry_on)
  rescue StandardError => error
    fail_unexpected(check, error)   # 분류 밖 오류도 검사가 '검사 중'으로 남지 않게 실패로 마감한다(10.3)
  end

  def record_transient_failure
    check = InstagramConnectionCheck.find_by(id: arguments.first)
    return unless check&.running?   # 이미 끝났거나 지워진 검사는 덮어쓰지 않는다

    check.fail!(step_number: check.current_step_number || 3, error_code: "temporary")
  end

  private

  def fail_unexpected(check, error)
    Rails.error.report(error, handled: true, severity: :error)
    check.fail!(step_number: check.current_step_number || 3, error_code: "temporary") if check&.running?
  end
end
