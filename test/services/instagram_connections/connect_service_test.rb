require "test_helper"

class InstagramConnections::ConnectServiceTest < ActiveSupport::TestCase
  teardown { WebMock.reset! }

  def build_running_check
    travel_to Time.current
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_2)
    check.save!
    check
  end

  test "검사 통과 후 호출하면 연결을 만들고 검사를 연결한다" do
    # ACC-001·ACC-002
    check = build_running_check
    connection = InstagramConnections::ConnectService.new(check: check, account_info: account_info).call

    assert connection.persisted?
    assert_equal ConnectionTestData::ACCOUNT_ID, connection.instagram_account_id
    assert_equal "0002", connection.token_last4
    assert_nil connection.last_error_code
    assert_nil connection.last_error_message
    assert_nil connection.last_check_state   # 확인 이력 없음 — 새 연결 계약
    assert_nil connection.last_check_attempted_at
    assert_nil connection.last_check_error_code
    assert_nil connection.last_check_error_message
    assert_equal "active", connection.status
    assert_equal connection.status, connection.computed_status
    assert_equal check.reload.instagram_connection_id, connection.id
    assert_equal 1, InstagramConnection.count
  end

  test "기존 연결이 있으면 그 행을 교체하고 연결은 1행이다" do
    # ACC-001
    existing = create_connection!
    check = build_running_check
    info = account_info.merge("username" => "replaced")
    InstagramConnections::ConnectService.new(check: check, account_info: info).call

    assert_equal 1, InstagramConnection.count
    assert_equal existing.id, InstagramConnection.current.id
    assert_equal "replaced", InstagramConnection.current.username
    assert_equal "0002", InstagramConnection.current.token_last4
  end

  test "검사 기록이 없거나 running이 아니면 RecordNotFound이고 연결을 만들지 않는다" do
    # 10.3 — 멱등성
    assert_raises(ActiveRecord::RecordNotFound) do
      InstagramConnections::ConnectService.new(check: InstagramConnectionCheck.new(id: 0), account_info: account_info).call
    end

    check = build_running_check
    check.fail!(step_number: 1, error_code: "temporary")
    assert_raises(ActiveRecord::RecordNotFound) do
      InstagramConnections::ConnectService.new(check: check, account_info: account_info).call
    end
    assert InstagramConnection.none?
  end
end
