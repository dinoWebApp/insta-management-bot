require "test_helper"

class InstagramConnections::RefreshTokenServiceTest < ActiveSupport::TestCase
  teardown do
    travel_back
    WebMock.reset!
  end

  REFRESH_URL_RE = %r{\Ahttps://graph\.instagram\.com/refresh_access_token}

  def refresh(connection)
    InstagramConnections::RefreshTokenService.new(connection: connection).call.reload
  end

  test "발급 후 24시간이 지나지 않았으면 HTTP 호출 없이 skipped로 기록한다" do
    # ACC-003
    travel_to Time.current
    connection = create_connection!(token_issued_at: 23.hours.ago)

    result = refresh(connection)

    assert_equal "skipped", result.last_refresh_state
    assert_not_nil result.last_refresh_attempted_at
    assert_not_requested(:get, REFRESH_URL_RE)
  end

  test "갱신에 성공하면 새 토큰과 만료 시각을 저장한다" do
    # ACC-003 — 갱신 성공
    travel_to Time.current
    stub_instagram(:get, "refresh_access_token",
                   json: { "access_token" => ConnectionTestData::FAKE_TOKEN_2,
                           "token_type" => "bearer", "expires_in" => 5_183_977 })
    connection = create_connection!(token_issued_at: 25.hours.ago)

    result = refresh(connection)

    assert_equal ConnectionTestData::FAKE_TOKEN_2, result.access_token
    assert_equal "0002", result.token_last4
    assert_equal Time.current.to_i, result.token_refreshed_at.to_i
    assert_equal (Time.current + 5_183_977.seconds).to_i, result.token_expires_at.to_i
    assert_equal "success", result.last_refresh_state
    assert_equal "active", result.status
  end

  test "토큰이 무효하면 갱신 실패로 기록하고 봇을 멈춘다" do
    # ACC-005 — 토큰 무효
    travel_to Time.current
    stub_instagram(:get, "refresh_access_token", status: 400,
                   json: { "error" => { "message" => "token invalid", "code" => 190 } })
    connection = create_connection!(token_issued_at: 25.hours.ago)
    enable_bot!

    result = refresh(connection)

    assert_equal "failed", result.last_refresh_state
    assert_equal "error", result.status
    assert result.last_error_message.present?
    assert_not BotSetting.current.enabled?
  end

  test "일시 오류는 실패로 기록하지만 연결 상태는 오류가 아니고 봇은 그대로다" do
    # 10.3 — 일시 오류
    travel_to Time.current
    WebMock.stub_request(:get, REFRESH_URL_RE).to_timeout
    connection = create_connection!(token_issued_at: 25.hours.ago)
    enable_bot!

    result = refresh(connection)

    assert_equal "failed", result.last_refresh_state
    assert_nil result.last_error_code
    assert_not_equal "error", result.status
    assert BotSetting.current.enabled?
  end

  test "응답에 access_token이 없으면 예외 없이 실패로 기록한다" do
    # 10.3 — 비정상 응답
    travel_to Time.current
    stub_instagram(:get, "refresh_access_token",
                   json: { "token_type" => "bearer", "expires_in" => 604_800 })
    connection = create_connection!(token_issued_at: 25.hours.ago)

    result = refresh(connection)

    assert_equal "failed", result.last_refresh_state
  end

  test "만료된 토큰은 HTTP 호출 없이 만료 오류로 기록하고 봇을 멈춘다" do
    # ACC-003·ACC-005 — 만료
    travel_to Time.current
    connection = create_connection!(token_expires_at: 1.minute.ago, token_issued_at: 61.days.ago)
    enable_bot!

    result = refresh(connection)

    assert_equal "failed", result.last_refresh_state
    assert_includes result.last_refresh_error_message, "만료"
    assert_equal "error", result.status
    assert_equal "expired", result.last_error_code
    assert_not BotSetting.current.enabled?
    assert_not_requested(:get, REFRESH_URL_RE)
  end
end
