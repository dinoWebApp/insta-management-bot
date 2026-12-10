require "test_helper"

class InstagramConnectionTest < ActiveSupport::TestCase
  def setup
    travel_to Time.current
  end

  def teardown
    travel_back
    WebMock.reset!
  end

  test "status는 active·check_failed·error만 허용하고 다른 값은 저장 실패한다" do
    # ACC-001 — 상태 3종(8.2)
    %w[active check_failed error].each do |status|
      assert create_connection_unsaved(status: status).valid?
    end
    %w[paused expiring refresh_failed ""].each do |status|
      assert_not create_connection_unsaved(status: status).valid?
    end
  end

  test "필수 항목과 token_last4 4자를 검증한다" do
    # ACC-001
    assert create_connection_unsaved.valid?
    assert_not create_connection_unsaved(username: nil).valid?
    assert_not create_connection_unsaved(token_last4: nil).valid?
    assert_not create_connection_unsaved(token_last4: "12").valid?
    assert_not create_connection_unsaved(token_issued_at: nil).valid?
    assert_not create_connection_unsaved(connected_at: nil).valid?
    assert_not create_connection_unsaved(status: nil).valid?
  end

  test "연결은 1행이고 singleton_key·계정 ID의 유일 제약이 있다" do
    # ACC-001 — 유일성
    connection = create_connection!
    duplicate = InstagramConnection.new(
      instagram_account_id: "17841400000000002", username: "second", name: "둘",
      access_token: ConnectionTestData::FAKE_TOKEN_2, token_last4: "0002",
      token_issued_at: 1.day.ago, status: "active", connected_at: 1.day.ago
    )
    assert_raises(ActiveRecord::RecordNotUnique) do
      duplicate.save!(validate: false)   # singleton_key 기본값 0 — 기존 행과 충돌
    end

    same_account = InstagramConnection.new(
      singleton_key: 2, instagram_account_id: connection.instagram_account_id, username: "again", name: "다시",
      access_token: ConnectionTestData::FAKE_TOKEN_2, token_last4: "0002",
      token_issued_at: 1.day.ago, status: "active", connected_at: 1.day.ago
    )
    assert_raises(ActiveRecord::RecordNotUnique) do
      same_account.save!(validate: false)
    end
    assert_equal connection.id, InstagramConnection.current.id
  end

  test "current는 유일한 연결 행이고 없으면 nil이다" do
    # ACC-001 — 연결 없음은 nil(8.2)
    assert_nil InstagramConnection.current
    connection = create_connection!
    assert_equal connection.id, InstagramConnection.current.id
  end

  test "computed_status는 오류·확인 이력이 없으면 active다" do
    # 8.2
    assert_equal "active", create_connection!.computed_status
  end

  test "computed_status는 마지막 확인이 실패면 check_failed, 성공이면 active다" do
    # 8.2
    assert_equal "check_failed", create_connection!(last_check_state: "failed").computed_status
    assert_equal "active", InstagramConnection.create!(
      singleton_key: 1, instagram_account_id: "17841400000000002", username: "second", name: "둘",
      access_token: ConnectionTestData::FAKE_TOKEN_2, token_last4: "0002",
      token_issued_at: 1.day.ago, status: "active", connected_at: 1.day.ago,
      last_check_state: "success"
    ).computed_status
  end

  test "computed_status는 오류 코드가 있으면 error이고 확인 실패보다 우선한다" do
    # 8.2 — 우선순위 오류 > 확인 실패
    assert_equal "error", create_connection!(last_error_code: "190").computed_status
    InstagramConnection.delete_all
    both = create_connection!(
      last_error_code: "190", last_error_message: "토큰이 유효하지 않습니다",
      last_check_state: "failed", last_check_error_code: "temporary"
    )
    assert_equal "error", both.computed_status
  end

  test "recompute_status!는 active·check_failed일 때 봇을 그대로 둔다" do
    # ACC-005 — 오류가 아닌 상태는 봇에 영향 없음
    active = create_connection!
    enable_bot!
    active.recompute_status!
    assert_equal "active", active.status
    assert BotSetting.current.enabled?

    check_failed = create_connection!(
      singleton_key: 1, instagram_account_id: "17841400000000002", username: "second", name: "둘",
      access_token: ConnectionTestData::FAKE_TOKEN_2, token_last4: "0002",
      token_issued_at: 1.day.ago, status: "active", connected_at: 1.day.ago,
      last_check_state: "failed"
    )
    check_failed.recompute_status!
    assert_equal "check_failed", check_failed.status
    assert BotSetting.current.enabled?
  end

  test "recompute_status!는 error일 때만 봇을 멈춘다" do
    # ACC-005
    connection = create_connection!(last_error_code: "190")
    enable_bot!
    connection.recompute_status!

    assert_equal "error", connection.status
    assert_not BotSetting.current.enabled?
  end

  test "mark_broken!은 오류 코드·메시지를 기록하고 error로 바꿔 봇을 멈춘다" do
    # ACC-005
    connection = create_connection!
    enable_bot!
    connection.mark_broken!(code: "190", message: "토큰이 유효하지 않습니다")

    assert_equal "error", connection.status
    assert_equal "190", connection.last_error_code
    assert_equal "토큰이 유효하지 않습니다", connection.last_error_message
    assert_not BotSetting.current.enabled?
  end

  test "record_check!은 성공과 실패를 기록하고 확인 시각을 남긴다" do
    # ACC-003 — 연결 정기 확인 기록
    connection = create_connection!
    connection.record_check!(state: "success")

    assert_equal "success", connection.last_check_state
    assert_nil connection.last_check_error_code
    assert_nil connection.last_check_error_message
    assert_not_nil connection.last_check_attempted_at
    assert_equal "active", connection.status

    connection.record_check!(state: "failed", code: "temporary", message: "일시 오류입니다.")

    assert_equal "failed", connection.reload.last_check_state
    assert_equal "temporary", connection.last_check_error_code
    assert_equal "일시 오류입니다.", connection.last_check_error_message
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

  test "access_token은 저장 시 암호화되고 읽으면 평문으로 돌아온다" do
    # SEC-004
    connection = create_connection!
    raw = ActiveRecord::Base.connection.select_value(
      "SELECT access_token FROM instagram_connections WHERE id = #{connection.id}"
    )
    assert_not_includes raw.to_s, ConnectionTestData::FAKE_TOKEN_1
    assert_equal ConnectionTestData::FAKE_TOKEN_1, connection.reload.access_token
  end

  test "만료·갱신 메서드는 새 계약에 없다" do
    # ACC-003 — 자동 갱신 없음, 만료 시각 저장 안 함
    connection = create_connection!
    %w[expired? expiring? refreshable? days_until_expiry].each do |gone|
      assert_not connection.respond_to?(gone), "#{gone}은(는) 없어야 한다"
    end
  end

  private

  def create_connection_unsaved(**overrides)
    InstagramConnection.new(
      singleton_key: 0, instagram_account_id: ACCOUNT_ID, username: "tester", name: "테스터",
      access_token: ConnectionTestData::FAKE_TOKEN_1, token_last4: "0001",
      token_issued_at: 2.days.ago, status: "active", connected_at: 2.days.ago
    ).tap { |connection| connection.assign_attributes(overrides) }
  end
end
