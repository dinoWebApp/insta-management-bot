require "test_helper"

class InstagramConnections::DisconnectServiceTest < ActiveSupport::TestCase
  teardown do
    travel_back
    WebMock.reset!
  end

  test "해제하면 봇을 멈추고 연결·검사 기록을 모두 지운다" do
    # ACC-005·ACC-006
    travel_to Time.current
    connection = create_connection!
    running = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1)
    running.save!
    travel 11.minutes   # running 중복 생성 제약을 피하기 위해 시간을 뒤로 돌린다(10.3)
    failed = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_2)
    failed.save!
    failed.fail!(step_number: 1, error_code: "invalid_token")
    enable_bot!

    result = InstagramConnections::DisconnectService.new(connection: connection).call

    assert result
    assert_not BotSetting.current.enabled?
    assert InstagramConnection.none?
    assert InstagramConnectionCheck.none?
  end
end
