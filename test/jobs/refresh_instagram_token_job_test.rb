require "test_helper"

class RefreshInstagramTokenJobTest < ActiveJob::TestCase
  teardown do
    travel_back
    WebMock.reset!
  end

  test "연결이 없으면 아무 것도 하지 않는다" do
    # ACC-003 — 멱등성
    assert_nothing_raised { RefreshInstagramTokenJob.perform_now }
    assert_not_requested(:get, %r{\Ahttps://graph\.instagram\.com})
  end

  test "갱신 가능한 연결의 토큰을 갱신한다" do
    # ACC-003 — 성공
    travel_to Time.current
    stub_instagram(:get, "refresh_access_token",
                   json: { "access_token" => ConnectionTestData::FAKE_TOKEN_2,
                           "token_type" => "bearer", "expires_in" => 5_183_977 })
    create_connection!(token_issued_at: 25.hours.ago)

    assert_nothing_raised { RefreshInstagramTokenJob.perform_now }

    assert_equal "success", InstagramConnection.current.last_refresh_state
    assert_equal "0002", InstagramConnection.current.token_last4
  end
end
