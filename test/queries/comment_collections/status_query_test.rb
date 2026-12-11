# frozen_string_literal: true

require "test_helper"

class CommentCollections::StatusQueryTest < ActiveSupport::TestCase
  setup do
    travel_to Time.current
    @state = CollectionState.current
  end

  teardown do
    travel_back
    WebMock.reset!
  end

  def run_query(connection:, interval_minutes: 1, target_post_days: 30)
    CommentCollections::StatusQuery.new(
      connection: connection, interval_minutes: interval_minutes,
      target_post_days: target_post_days, now: Time.current
    ).call
  end

  test "연결이 없으면 대기(idle)다" do
    # 8.3 — 대기
    result = run_query(connection: nil)

    assert_equal "idle", result.status
    assert_nil result.next_run_at
    assert_equal 0, result.post_count
  end

  test "연결이 오류면 정지이고 사유는 연결 오류 메시지다" do
    # 8.3 · ACC-005 — 정지
    connection = create_connection!(status: "error", last_error_code: "190", last_error_message: "토큰이 만료되었습니다")

    result = run_query(connection: connection)

    assert_equal "stopped", result.status
    assert_equal "connection_error", result.pause_reason
    assert_equal "토큰이 만료되었습니다", result.pause_message
  end

  test "멈춤 복구 시각이 미래면 정지이고 다음 실행은 복구 시각이다" do
    # 8.3 · COL-004 — 정지
    connection = create_connection!
    @state.pause_for_rate_limit!(regain_access_in: 7, at: Time.current)

    result = run_query(connection: connection)

    assert_equal "stopped", result.status
    assert_equal "rate_limited", result.pause_reason
    assert_equal 7.minutes.from_now, result.paused_until
    assert_equal 7.minutes.from_now, result.next_run_at
  end

  test "마지막 성공이 주기의 3배를 넘으면 지연, 정확히 3배는 정상이다" do
    # COL-005 — 경계(3배)
    connection = create_connection!
    @state.update!(last_success_at: 3.minutes.ago)

    assert_equal "ok", run_query(connection: connection, interval_minutes: 1).status

    @state.update!(last_success_at: 3.minutes.ago - 1.second)
    assert_equal "delayed", run_query(connection: connection, interval_minutes: 1).status
  end

  test "next_run_at은 마지막 시각 + 주기다" do
    # 8.3 — 화면 표시용
    connection = create_connection!
    @state.update!(last_attempt_at: Time.current, last_success_at: Time.current)

    result = run_query(connection: connection, interval_minutes: 5)

    assert_equal 5.minutes.from_now, result.next_run_at
    assert_equal "ok", result.status
  end

  test "post_count·comment_count는 대상 기간 안의 게시글·댓글만 센다" do
    # COL-003 — 집계 범위
    connection = create_connection!
    inside = CollectionTestData.create_post!(posted_at: 10.days.ago)
    CollectionTestData.create_post!(posted_at: 40.days.ago) # 기간 밖 게시글
    CollectionTestData.create_comment!(post: inside)
    CollectionTestData.create_comment!(post: inside)
    outside_post = CollectionTestData.create_post!(posted_at: 40.days.ago)
    CollectionTestData.create_comment!(post: outside_post) # 기간 밖 게시글의 댓글

    result = run_query(connection: connection, target_post_days: 30)

    assert_equal 1, result.post_count
    assert_equal 2, result.comment_count
  end
end
