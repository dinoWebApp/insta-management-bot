# frozen_string_literal: true

# 수집 상태(1행) — F4(PRD 8.3·11.2). 주기 판정·멈춤(COL-004)·지연(COL-005) 상태를 기록한다.
class CollectionState < ApplicationRecord
  # 다른 주기가 실행 중으로 보는 잠금 유효 시간 — 넘으면 끊긴 잠금으로 보고 무시한다
  LOCK_STALE_AFTER = 3.minutes
  # 주기 도달 판정 여유(설정 주기보다 조금 일찍 허용 — 매분 틱의 시간 오차 흡수)
  DUE_TOLERANCE = 5.seconds
  # 연속 실패 허용 횟수 — 넘으면 멈춘다(COL-009)
  MAX_CONSECUTIVE_FAILURES = 3
  # 연속 실패로 멈출 때의 대기 시간
  FAILURE_PAUSE = 15.minutes
  # 호출 한도 초과 시 복구 시각을 못 받았을 때의 기본 대기 시간(COL-004)
  DEFAULT_RATE_LIMIT_PAUSE = 15.minutes
  PAUSE_REASONS = %w[rate_limited connection_error].freeze
  STATUSES = %w[idle stopped delayed ok].freeze

  validates :singleton_key, presence: true, uniqueness: true
  validates :pause_reason, inclusion: { in: PAUSE_REASONS }, allow_nil: true

  # 설정과 같은 1행 패턴 — 동시 생성 경합은 DB 유니크 제약(singleton_key)이 받아준다.
  def self.current
    first || begin
      create!
    rescue ActiveRecord::RecordNotUnique
      first!
    end
  end

  # 설정 주기가 지났는가 — 마지막 시도 기준(−여유).
  def due?(interval_minutes:, at: Time.current)
    last_attempt_at.nil? || last_attempt_at <= at - interval_minutes.minutes + DUE_TOLERANCE
  end

  # 실행 잠금 획득 — 끊긴 잠금(3분 경과)은 덮어쓴다. 1행 UPDATE 성공 시에만 true.
  def acquire_lock!(at: Time.current)
    self.class.where(id: id)
              .where("locked_at IS NULL OR locked_at <= ?", at - LOCK_STALE_AFTER)
              .update_all(locked_at: at) == 1
  end

  # 잠금을 놓아준다. locked_at을 주면 그 시각으로 찍힌 잠금만 지운다 — 3분이 지나 새 주기가
  # 가져간 잠금을 늦게 끝난 옛 주기가 지우지 않는다. 인자 없으면 무조건 지운다.
  def release_lock!(locked_at: nil)
    scope = self.class.where(id: id)
    scope = scope.where(locked_at: locked_at) if locked_at
    released = scope.update_all(locked_at: nil) == 1
    if released
      self.locked_at = nil # update_all은 인스턴스 값을 바꾸지 않는다
      clear_attribute_change(:locked_at)
    end
    released
  end

  # 멈춤 중인가(COL-004).
  def paused?(at: Time.current)
    paused_until.present? && paused_until > at
  end

  # 호출 한도 초과로 멈춘다(COL-004) — 복구 시각을 API가 주면 그 시각, 없으면 기본 대기.
  def pause_for_rate_limit!(regain_access_in:, at: Time.current)
    wait = regain_access_in.present? ? regain_access_in.to_i.minutes : DEFAULT_RATE_LIMIT_PAUSE
    update!(
      paused_until: at + wait,
      pause_reason: "rate_limited",
      pause_message: "인스타그램 호출 한도를 초과해 수집을 멈췄습니다. 복구 시각에 자동으로 재개됩니다."
    )
  end

  # 연속 실패로 멈춘다(COL-009).
  def pause_for_failures!(at: Time.current)
    update!(
      paused_until: at + FAILURE_PAUSE,
      pause_reason: "connection_error",
      pause_message: "인스타그램 연결에 연속으로 실패해 수집을 잠시 멈췄습니다. 복구 시각에 자동으로 재개됩니다."
    )
  end

  # 복구 시각이 지나면 멈춤을 해제한다.
  def clear_pause!
    update!(paused_until: nil, pause_reason: nil, pause_message: nil)
  end

  def record_attempt!(at:)
    update!(last_attempt_at: at)
  end

  def record_success!(at:)
    update!(last_success_at: at, consecutive_failures: 0, last_error_code: nil, last_error_message: nil)
  end

  # 실패를 기록한다. 연속 실패가 상한에 닿으면 함께 멈추고 true를 반환한다(COL-009).
  def record_failure!(code:, message:, at: Time.current)
    self.consecutive_failures += 1
    update!(last_error_code: code.to_s, last_error_message: message, consecutive_failures: consecutive_failures)
    if consecutive_failures >= MAX_CONSECUTIVE_FAILURES
      pause_for_failures!(at: at)
      true
    else
      false
    end
  end

  # 수집 상태 판정(PRD 8.3) — 대기(idle)·정지(stopped)·지연(delayed)·정상(ok).
  def status(connection:, interval_minutes:, at: Time.current)
    return "idle" if connection.nil?
    return "stopped" if paused?(at:) || connection.computed_status == "error"

    basis = last_success_at || last_attempt_at
    if basis.present? && basis < at - interval_minutes.minutes * 3
      "delayed"
    else
      "ok"
    end
  end
end
