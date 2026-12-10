require "test_helper"

class InstagramConnectionTest < ActiveSupport::TestCase
  teardown { WebMock.reset! }

  def setup
    travel_to Time.current
  end

  def teardown
    travel_back
    WebMock.reset!
  end

  # 같은 테스트에서 여러 행을 만들 때 유니크 컬럼 충돌을 피한다
  def create_other_connection!(seq, **overrides)
    create_connection!(**{
      singleton_key: seq, instagram_account_id: "17841400000000#{seq.rjust(2, '0')}",
      username: "tester#{seq}", name: "테스터#{seq}"
    }.merge(overrides))
  end

  test "computed_status는 만료까지 30일이면 active다" do
    # 8.2
    connection = create_connection!(token_expires_at: 30.days.from_now)
    assert_equal "active", connection.computed_status
  end

  test "computed_status는 만료까지 정확히 7일이면 expiring, 30일이면 active다" do
    # 8.2 — expiring 경계(7일)
    assert_equal "expiring", create_connection!(token_expires_at: 7.days.from_now).computed_status
    assert_equal "active", create_other_connection!("02", token_expires_at: 7.days.from_now + 1.minute).computed_status
    assert_equal "expiring", create_other_connection!("03", token_expires_at: 6.days.from_now).computed_status
  end

  test "computed_status는 갱신 실패 이력이 있으면 refresh_failed다" do
    # 8.2
    connection = create_connection!(token_expires_at: 30.days.from_now, last_refresh_state: "failed")
    assert_equal "refresh_failed", connection.computed_status
  end

  test "computed_status는 오류 코드가 있으면 error고, 만료가 지났어도 error다" do
    # 8.2 — 오류 우선
    assert_equal "error", create_connection!(last_error_code: "190").computed_status
    assert_equal "error", create_other_connection!("02", token_expires_at: 1.minute.ago).computed_status
  end

  test "computed_status는 오류가 갱신 실패보다, 갱신 실패가 만료 임박보다 우선한다" do
    # 8.2 — 우선순위
    error_and_refresh_failed = create_connection!(last_error_code: "190", last_refresh_state: "failed")
    assert_equal "error", error_and_refresh_failed.computed_status

    refresh_failed_and_expiring = create_other_connection!(
      "02", token_expires_at: 3.days.from_now, last_refresh_state: "failed"
    )
    assert_equal "refresh_failed", refresh_failed_and_expiring.computed_status
  end

  test "days_until_expiry는 남은 시간을 올림한 일수이고 최소 0이다" do
    # 8.2 — 일수 계산
    assert_equal 3, create_connection!(token_expires_at: 2.days.from_now + 12.hours).days_until_expiry
    assert_equal 1, create_other_connection!("02", token_expires_at: 1.hour.from_now).days_until_expiry
    assert_equal 0, create_other_connection!("03", token_expires_at: 1.minute.ago).days_until_expiry
  end

  test "expiry_estimated?는 갱신 이력이 없으면 true다" do
    # 8.2 — 만료 추정
    assert create_connection!(token_refreshed_at: nil).expiry_estimated?
    assert_not create_other_connection!("02", token_refreshed_at: 1.hour.ago).expiry_estimated?
  end

  test "refreshable?는 마지막 발급 후 24시간이 지났을 때만 true다" do
    # ACC-003
    assert_not create_connection!(token_issued_at: 23.hours.ago).refreshable?
    assert create_other_connection!("02", token_issued_at: 25.hours.ago).refreshable?

    refreshed_recently = create_other_connection!("03", token_issued_at: 2.days.ago, token_refreshed_at: 23.hours.ago)
    assert_not refreshed_recently.refreshable?

    refreshed_earlier = create_other_connection!("04", token_issued_at: 2.days.ago, token_refreshed_at: 25.hours.ago)
    assert refreshed_earlier.refreshable?
  end

  test "mark_broken!은 상태를 error로 기록하고 봇을 멈춘다" do
    # ACC-005
    connection = create_connection!
    enable_bot!
    connection.mark_broken!(code: "190", message: "토큰이 유효하지 않습니다")

    assert_equal "error", connection.status
    assert_equal "190", connection.last_error_code
    assert_equal "토큰이 유효하지 않습니다", connection.last_error_message
    assert_not BotSetting.current.enabled?
  end

  test "recompute_status!가 오류가 아닌 상태를 내면 봇은 그대로다" do
    # ACC-005 — 정상 상태는 봇에 영향 없음
    connection = create_connection!(token_expires_at: 30.days.from_now)
    enable_bot!
    connection.recompute_status!

    assert_equal "active", connection.status
    assert BotSetting.current.enabled?
  end

  test "만료된 연결은 recompute_status!로 error가 되고 봇이 멈춘다" do
    # ACC-005 — 만료
    connection = create_connection!(token_expires_at: 1.minute.ago)
    enable_bot!
    connection.recompute_status!

    assert_equal "error", connection.status
    assert_not BotSetting.current.enabled?
  end

  test "access_token은 저장 시 암호화되고 읽으면 평문으로 돌아온다" do
    # SEC-004
    connection = create_connection!
    raw = ActiveRecord::Base.connection.select_value(
      "SELECT access_token FROM instagram_connections WHERE id = #{connection.id}"
    )
    assert_not_includes raw.to_s, ConnectionTestData::FAKE_TOKEN_1
    assert_equal ConnectionTestData::FAKE_TOKEN_1, connection.reload.access_token
  end

  test "record_api_usage!는 call_count를 반올림해 기록하고 빈 값은 무시한다" do
    # 10.1.1 — 호출 한도 사용 비율
    connection = create_connection!
    connection.record_api_usage!({ call_count: 33.4 })
    assert_equal 33, connection.api_usage_percent
    connection.record_api_usage!({ call_count: 33.6 })
    assert_equal 34, connection.reload.api_usage_percent

    checked_at = connection.api_usage_checked_at
    connection.record_api_usage!(nil)
    connection.record_api_usage!({})
    assert_equal 34, connection.reload.api_usage_percent
    assert_equal checked_at, connection.api_usage_checked_at
  end

  test "연결은 1행이고 current는 그 행이다" do
    # ACC-001 — 유일성
    connection = create_connection!
    duplicate = InstagramConnection.new(
      instagram_account_id: "17841400000000002", username: "second", name: "둘",
      access_token: ConnectionTestData::FAKE_TOKEN_2, token_last4: "0002",
      token_issued_at: 1.day.ago, token_expires_at: 50.days.from_now,
      status: "active", connected_at: 1.day.ago
    )
    assert_raises(ActiveRecord::RecordNotUnique) do
      duplicate.save!(validate: false)   # singleton_key·계정 ID의 DB 유니크 제약
    end
    assert_equal connection.id, InstagramConnection.current.id
  end

  test "status·token_last4·필수 시각을 검증한다" do
    # ACC-001 — 검증
    assert_not create_connection_unsaved(status: "paused").valid?
    %w[active expiring refresh_failed error].each do |status|
      assert create_connection_unsaved(status: status).valid?
    end
    assert_not create_connection_unsaved(token_last4: "12").valid?
    assert_not create_connection_unsaved(token_expires_at: nil).valid?
    assert_not create_connection_unsaved(connected_at: nil).valid?
  end

  private

  def create_connection_unsaved(**overrides)
    InstagramConnection.new(
      instagram_account_id: ACCOUNT_ID, username: "tester", name: "테스터",
      access_token: ConnectionTestData::FAKE_TOKEN_1, token_last4: "0001",
      token_issued_at: 2.days.ago, token_expires_at: 58.days.from_now,
      status: "active", connected_at: 2.days.ago
    ).tap { |connection| connection.assign_attributes(overrides) }
  end
end
