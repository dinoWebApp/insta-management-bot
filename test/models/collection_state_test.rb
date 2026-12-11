# frozen_string_literal: true

require "test_helper"

class CollectionStateTest < ActiveSupport::TestCase
  setup do
    travel_to Time.current
  end

  teardown do
    travel_back
    WebMock.reset!
  end

  test "current는 항상 같은 1행을 돌려준다" do
    # 11.2 — 수집 상태 1행
    first = CollectionState.current
    assert_equal first.id, CollectionState.current.id
    assert_equal 1, CollectionState.count
  end

  test "due? — 마지막 시도가 없으면 바로, 주기에서 5초 여유를 뺀 시점부터 대상이다" do
    # F4 — 주기 판정(경계: 5초 여유)
    state = CollectionState.current
    assert state.due?(interval_minutes: 10, at: Time.current) # 시도 전

    state.record_attempt!(at: Time.current)
    assert_not state.due?(interval_minutes: 10, at: 9.minutes.from_now + 54.seconds) # 아직 여유 안 지남
    assert state.due?(interval_minutes: 10, at: 9.minutes.from_now + 55.seconds) # 경계 — 주기 10분 − 여유 5초
    assert state.due?(interval_minutes: 10, at: 10.minutes.from_now)
  end

  test "acquire_lock!은 잠금이 없거나 3분 넘게 오래된 잠금만 가져온다" do
    # F4 — 동시 실행 방지(3분 경계)
    state = CollectionState.current
    assert state.acquire_lock!(at: Time.current)
    assert_equal Time.current, state.reload.locked_at

    assert_not state.acquire_lock!(at: 1.minute.from_now) # 실행 중
    assert state.acquire_lock!(at: 3.minutes.from_now) # 경계 — 정확히 3분 된 잠금은 끊긴 것
    assert_equal 3.minutes.from_now, state.reload.locked_at
  end

  test "release_lock!은 잠금을 푼다" do
    # F4 — 주기가 어떤 결과로 끝나도 잠금은 풀린다
    state = CollectionState.current
    state.acquire_lock!(at: Time.current)
    state.release_lock!
    assert_nil state.reload.locked_at
  end

  test "release_lock!(locked_at:)은 같은 시각으로 찍힌 잠금만 지운다" do
    # F4 — 내가 찍은 잠금만 놓는다(3분 takeover 뒤 늦게 끝난 옛 주기가 새 주기의 잠금을 지우지 않게)
    state = CollectionState.current
    state.acquire_lock!(at: Time.current)

    state.release_lock!(locked_at: 1.minute.from_now) # 다른 시각 — 지우지 않는다
    assert_equal Time.current, state.reload.locked_at

    state.release_lock!(locked_at: Time.current) # 내가 찍은 시각 — 지운다
    assert_nil state.reload.locked_at
  end

  test "release_lock!(locked_at:)은 새 주기가 가져간 잠금을 남긴다" do
    # F4 — takeover 보호: 옛 주기가 찍은 시각으로는 이미 바뀐 잠금이 지워지지 않는다
    state = CollectionState.current
    state.acquire_lock!(at: Time.current)
    state.acquire_lock!(at: 3.minutes.from_now) # 끊긴 잠금으로 새 주기가 가져간다

    state.release_lock!(locked_at: Time.current) # 옛 주기의 시각
    assert_equal 3.minutes.from_now, state.reload.locked_at # 새 주기의 잠금은 그대로

    state.release_lock!(locked_at: 3.minutes.from_now) # 새 주기가 자기 잠금을 놓는다
    assert_nil state.reload.locked_at
  end

  test "paused?는 복구 시각이 미래일 때만 참이다" do
    # COL-004 — 경계: 복구 시각이 정확히 지금이면 풀린 것
    state = CollectionState.current
    assert_not state.paused?(at: Time.current)

    state.pause_for_rate_limit!(regain_access_in: 7, at: Time.current)
    assert state.paused?(at: 6.minutes.from_now)
    assert_not state.paused?(at: 7.minutes.from_now) # 경계
    assert_not state.paused?(at: 8.minutes.from_now)
  end

  test "pause_for_rate_limit!은 복구 시각과 사유를 기록한다 — 복구 분이 없으면 15분이다" do
    # COL-004 — 경계: 기본 15분
    state = CollectionState.current
    state.pause_for_rate_limit!(regain_access_in: 7, at: Time.current)
    assert_equal 7.minutes.from_now, state.reload.paused_until
    assert_equal "rate_limited", state.pause_reason

    other = CollectionState.current
    other.clear_pause!
    other.pause_for_rate_limit!(regain_access_in: nil, at: Time.current)
    assert_equal 15.minutes.from_now, other.reload.paused_until
    assert_equal "rate_limited", other.pause_reason
  end

  test "clear_pause!은 멈춤을 모두 지운다" do
    # COL-004 — 복구 시각이 지나면 멈춤을 풀고 진행한다
    state = CollectionState.current
    state.pause_for_rate_limit!(regain_access_in: 7, at: Time.current)
    state.clear_pause!
    assert_nil state.reload.paused_until
    assert_nil state.pause_reason
    assert_nil state.pause_message
  end

  test "record_failure!은 연속 실패를 세고 3회째에 멈춤으로 바꾼다" do
    # COL-009 — 경계: 3회
    state = CollectionState.current
    assert_not state.record_failure!(code: 1, message: "x", at: Time.current)
    assert_not state.record_failure!(code: 1, message: "x", at: Time.current)
    assert state.record_failure!(code: 1, message: "x", at: Time.current)
    assert_equal 15.minutes.from_now, state.reload.paused_until
    assert_equal "connection_error", state.pause_reason
    assert_equal 3, state.consecutive_failures
  end

  test "record_success!은 성공 시각을 남기고 연속 실패·오류를 지운다" do
    # COL-009 — 주기가 성공하면 연속 실패 수는 0
    state = CollectionState.current
    state.record_failure!(code: 1, message: "x", at: Time.current)
    state.record_success!(at: 1.minute.from_now)
    assert_equal 0, state.reload.consecutive_failures
    assert_nil state.last_error_code
    assert_nil state.last_error_message
    assert_equal 1.minute.from_now, state.last_success_at
  end

  test "status — 연결이 없으면 idle이다" do
    # 8.3
    assert_equal "idle", CollectionState.current.status(connection: nil, interval_minutes: 1, at: Time.current)
  end

  test "status — 멈춤 중이거나 연결 오류면 stopped이다" do
    # 8.3 · COL-004 · ACC-005
    connection = create_connection!
    state = CollectionState.current
    state.pause_for_rate_limit!(regain_access_in: 7, at: Time.current)
    assert_equal "stopped", state.status(connection: connection, interval_minutes: 1, at: Time.current)

    state.clear_pause!
    connection.update!(status: "error", last_error_code: "190") # mark_broken!과 같은 상태
    assert_equal "stopped", state.status(connection: connection.reload, interval_minutes: 1, at: Time.current)
  end

  test "status — 마지막 성공이 주기의 3배를 넘으면 delayed, 정확히 3배는 지연이 아니다" do
    # COL-005 — 경계: 정확히 3배
    connection = create_connection!
    state = CollectionState.current
    state.update!(last_success_at: 30.minutes.ago)
    assert_equal "ok", state.status(connection: connection, interval_minutes: 10, at: Time.current)

    state.update!(last_success_at: 30.minutes.ago - 1.second)
    assert_equal "delayed", state.status(connection: connection, interval_minutes: 10, at: Time.current)
  end

  test "status — 성공 기록이 없으면 마지막 시도를 기준으로 판정한다" do
    # 8.3
    connection = create_connection!
    state = CollectionState.current
    state.update!(last_attempt_at: 5.minutes.ago, last_success_at: nil)
    assert_equal "delayed", state.status(connection: connection, interval_minutes: 1, at: Time.current)
  end
end
