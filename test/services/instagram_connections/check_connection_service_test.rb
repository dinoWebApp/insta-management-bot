require "test_helper"

class InstagramConnections::CheckConnectionServiceTest < ActiveSupport::TestCase
  teardown do
    travel_back
    BotSetting.current.update!(enabled: false)
  end

  def check_connection(client, connection: @connection)
    result = nil
    assert_nothing_raised do   # 10.3 — 서비스가 Instagram 오류를 밖으로 던지지 않는다
      result = InstagramConnections::CheckConnectionService.new(connection: connection, client: client).call
    end
    [ result, connection.reload ]
  end

  test "연결된 계정이 목록에 있으면 확인에 성공하고 계정 정보를 갱신한다" do
    # ACC-003 — 성공
    @connection = create_connection!(followers_count: 1, media_count: 1)
    client = ConnectionTestData::FakeInstagramClient.new

    _result, connection = check_connection(client)

    assert_equal [ :assigned_accounts, :account_info ], client.calls
    assert_equal "success", connection.last_check_state
    assert_not_nil connection.last_check_attempted_at
    assert_nil connection.last_check_error_code
    assert_nil connection.last_check_error_message
    assert_nil connection.last_error_code
    assert_equal "active", connection.status
    assert_equal 1200, connection.followers_count   # account_info 응답으로 갱신
    assert_equal 34, connection.media_count
    assert_equal 12, connection.api_usage_percent   # 사용량 기록
  end

  test "목록에 연결된 계정이 없으면 확인 실패 + 연결 error + 봇 정지" do
    # ACC-005 — 계정 제외(앱 제거·포트폴리오 이동)
    @connection = create_connection!
    enable_bot!
    client = ConnectionTestData::FakeInstagramClient.new(accounts: [])

    _result, connection = check_connection(client)

    assert_equal "failed", connection.last_check_state
    assert_equal "account_removed", connection.last_check_error_code
    assert_equal "error", connection.status
    assert_not BotSetting.current.enabled?
  end

  test "토큰 무효·권한·계정 유형 오류는 확인 실패 + 연결 error + 봇 정지" do
    # ACC-004·ACC-005
    cases = [
      Instagram::InvalidTokenError.new("stub", code: 190),
      Instagram::AccountTypeError.new("stub", code: 10),
      Instagram::PermissionDeniedError.new("stub", code: 10)
    ]
    cases.each do |error|
      InstagramConnection.delete_all   # 연결은 계정 id 유일 — 반복 생성을 위해 이전 행을 지운다
      @connection = create_connection!
      enable_bot!
      client = ConnectionTestData::FakeInstagramClient.new(fail_with: error)

      _result, connection = check_connection(client)

      assert_equal "failed", connection.last_check_state, error.class.name
      assert_equal error.code.to_s, connection.last_check_error_code, error.class.name
      assert_equal "error", connection.status, error.class.name
      assert_not BotSetting.current.enabled?, error.class.name
    end
  end

  test "계정 제한(368)은 확인 실패 + 연결 error + 봇 정지다" do
    # RPL-010·ACC-005 — 계정 제한은 재시도 없이 봇 자동 정지
    @connection = create_connection!
    enable_bot!
    client = ConnectionTestData::FakeInstagramClient.new(
      fail_with: Instagram::AccountRestrictedError.new("stub", code: 368)
    )

    _result, connection = check_connection(client)

    assert_equal "failed", connection.last_check_state
    assert_equal "368", connection.last_check_error_code
    assert_includes connection.last_check_error_message, "계정이 제한"
    assert_equal "368", connection.last_error_code
    assert_equal "error", connection.status
    assert_not BotSetting.current.enabled?
  end

  test "assigned_accounts의 data 항목이 해시가 아니어도 오류 없이 확인 실패로 기록한다" do
    # ACC-004·10.3 — 응답 형태가 예시와 다를 때(TypeError)
    @connection = create_connection!
    enable_bot!
    client = ConnectionTestData::FakeInstagramClient.new(accounts: [ [ "id", "1" ] ])

    _result, connection = check_connection(client)

    assert_equal "failed", connection.last_check_state
    assert_equal "check_failed", connection.status
    assert BotSetting.current.enabled?
  end

  test "account_info 응답에 username이 없어도 오류 없이 확인 실패로 기록한다" do
    # ACC-004·10.3 — RecordInvalid가 밖으로 새지 않고 이전 값 유지
    @connection = create_connection!
    enable_bot!
    client = ConnectionTestData::FakeInstagramClient.new
    def client.account_info(account_id:, **)
      super.except("username")
    end

    _result, connection = check_connection(client)

    assert_equal "tester", connection.username   # 이전 값 그대로
    assert_equal "failed", connection.last_check_state
    assert_equal "check_failed", connection.status
    assert BotSetting.current.enabled?
  end

  test "일시 오류·한도·기타 오류는 확인 실패만 기록하고 봇은 그대로다" do
    # ACC-004 — 오류와 확인 실패의 구분
    cases = [
      Instagram::TransientError.new("stub"),
      Instagram::RateLimitError.new("stub", code: 4),
      Instagram::ApiError.new("stub", code: 999)
    ]
    cases.each do |error|
      InstagramConnection.delete_all   # 연결은 계정 id 유일 — 반복 생성을 위해 이전 행을 지운다
      @connection = create_connection!
      enable_bot!
      client = ConnectionTestData::FakeInstagramClient.new(fail_with: error)

      _result, connection = check_connection(client)

      assert_equal "failed", connection.last_check_state, error.class.name
      assert_equal "check_failed", connection.status, error.class.name
      assert_nil connection.last_error_code, error.class.name
      assert BotSetting.current.enabled?, error.class.name
    end
  end

  test "이전에 error였던 연결이 확인에 성공하면 지난 오류가 지워지고 상태는 active가 된다" do
    # 8.2 — 자동 정지 해제는 운영자 몫이므로 봇 켜짐 여부는 되돌리지 않는다
    @connection = create_connection!(last_error_code: "190", last_error_message: "토큰 무효")
    @connection.recompute_status!
    assert_equal "error", @connection.status
    client = ConnectionTestData::FakeInstagramClient.new

    _result, connection = check_connection(client)

    assert_nil connection.last_error_code
    assert_nil connection.last_error_message
    assert_equal "success", connection.last_check_state
    assert_equal "active", connection.status
    assert_not BotSetting.current.enabled?   # 켜짐 여부는 되돌리지 않음
  end

  test "계정 조회 실패 시에도 서비스가 오류를 던지지 않는다" do
    # 10.3 — 잡이 재시도하지 않으므로 서비스가 마감한다
    @connection = create_connection!
    client = ConnectionTestData::FakeInstagramClient.new(
      fail_with: Instagram::TransientError.new("stub"), fail_on: :account_info
    )

    _result, connection = check_connection(client)

    assert_equal "failed", connection.last_check_state
    assert_equal "check_failed", connection.status
  end
end
