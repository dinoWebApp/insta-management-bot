require "test_helper"

class InstagramConnections::VerifyServiceTest < ActiveSupport::TestCase
  teardown { WebMock.reset! }

  def build_running_check
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_2)
    check.save!
    check
  end

  def verify(client)
    check = build_running_check
    InstagramConnections::VerifyService.new(check: check, client: client).call
    check.reload
  end

  test "세 단계를 모두 통과하면 연결이 만들어지고 검사가 passed가 된다" do
    # ACC-002
    check = verify(ConnectionTestData::FakeInstagramClient.new)

    assert_equal "passed", check.state
    assert_equal "passed", check.step_account
    assert_equal "passed", check.step_media
    assert_equal "passed", check.step_comments
    assert_nil check.access_token   # SEC-004 — 검사용 토큰 비움
    assert_equal 1, InstagramConnection.count
    connection = InstagramConnection.current
    assert_equal ConnectionTestData::ACCOUNT_ID, connection.instagram_account_id
    assert_equal "tester", connection.username
    assert_equal 1200, connection.followers_count
    assert_equal "0002", connection.token_last4
    assert_equal check.reload.instagram_connection_id, connection.id
    assert_equal 12, connection.api_usage_percent   # 가짜 클라이언트 usage
  end

  test "개인 계정은 1단계에서 실패하고 연결이 만들어지지 않는다" do
    # ACC-001
    check = verify(ConnectionTestData::FakeInstagramClient.new(account_type: "PERSONAL"))

    assert_equal "failed", check.state
    assert_equal 1, check.failed_step
    assert_equal "account_type", check.error_code
    assert_equal "failed", check.step_account
    assert_equal "skipped", check.step_media
    assert InstagramConnection.none?
  end

  test "단계별 오류를 올바른 오류 코드로 기록하고 연결을 만들지 않는다" do
    # ACC-002·10.1.1 오류 분류
    cases = [
      [ Instagram::InvalidTokenError.new("stub", code: 190), "invalid_token" ],
      [ Instagram::PermissionDeniedError.new("stub", code: 10), "permission_denied" ],
      [ Instagram::RateLimitError.new("stub", code: 4), "rate_limited" ],
      [ Instagram::ApiError.new("stub", code: 999), "temporary" ]
    ]
    cases.each do |error, expected_code|
      check = verify(ConnectionTestData::FakeInstagramClient.new(fail_with: error))

      assert_equal "failed", check.state
      assert_equal expected_code, check.error_code
      assert_equal 1, check.failed_step
      assert_nil check.access_token
    end
    assert InstagramConnection.none?
  end

  test "2단계에서 실패하면 1단계만 passed다" do
    # ACC-002 — 단계별 마감
    media_error = Instagram::RateLimitError.new("stub", code: 4)
    media_only_client = Class.new(ConnectionTestData::FakeInstagramClient) do
      def media_list(**)
        raise Instagram::RateLimitError.new("stub", code: 4)
      end
    end
    check = verify(media_only_client.new)
    assert_equal %w[passed failed skipped], [ check.step_account, check.step_media, check.step_comments ]
    assert_equal 2, check.failed_step
    assert_equal "rate_limited", check.error_code
    assert InstagramConnection.none?
  end

  test "게시글이 없으면 3단계에서 no_media로 실패한다" do
    # ACC-002 — 게시글 없음
    check = verify(ConnectionTestData::FakeInstagramClient.new(media: []))

    assert_equal "failed", check.state
    assert_equal "no_media", check.error_code
    assert_equal 3, check.failed_step
    assert_equal %w[passed passed failed], [ check.step_account, check.step_media, check.step_comments ]
    assert InstagramConnection.none?
  end

  test "일시 오류는 오류를 그대로 던지고 검사는 running 상태와 토큰을 유지한다" do
    # 10.3 — 잡이 재시도한다
    transient = Instagram::TransientError.new("stub")
    check = build_running_check
    service = InstagramConnections::VerifyService.new(
      check: check, client: ConnectionTestData::FakeInstagramClient.new(fail_with: transient)
    )

    assert_raises(Instagram::TransientError) { service.call }
    assert check.reload.running?
    assert_equal ConnectionTestData::FAKE_TOKEN_2, check.access_token
    assert InstagramConnection.none?
  end

  test "이미 끝난 검사는 다시 실행하지 않는다" do
    # 10.3 — 멱등성
    client = ConnectionTestData::FakeInstagramClient.new
    check = build_running_check
    InstagramConnections::VerifyService.new(check: check, client: client).call
    assert_equal [ :account_info, :media_list, :comments ], client.calls

    client2 = ConnectionTestData::FakeInstagramClient.new
    InstagramConnections::VerifyService.new(check: check, client: client2).call
    assert_empty client2.calls
  end

  test "검사가 실패해도 기존 연결은 그대로고 연결은 1행이다" do
    # ACC-007 — 실패한 새 토큰은 기존 연결을 대체하지 않는다
    existing = create_connection!
    check = build_running_check
    InstagramConnections::VerifyService.new(
      check: check, client: ConnectionTestData::FakeInstagramClient.new(account_type: "PERSONAL")
    ).call

    assert_equal 1, InstagramConnection.count
    assert_equal existing.reload.id, InstagramConnection.current.id
    assert_equal "0001", InstagramConnection.current.token_last4
    assert_equal "active", InstagramConnection.current.status
  end

  test "검사 중 기록이 지워지면 RecordNotFound로 끝나고 연결을 만들지 않는다" do
    # F2 — 해제 경합(멱등)
    check = build_running_check
    service = InstagramConnections::VerifyService.new(
      check: check, client: ConnectionTestData::FakeInstagramClient.new
    )
    # 검사 중 다른 요청이 검사 기록을 지웠다고 가정 — 메모리 객체를 얼리지 않게 SQL로 지운다
    InstagramConnectionCheck.where(id: check.id).delete_all

    assert_raises(ActiveRecord::RecordNotFound) { service.call }
    assert InstagramConnection.none?
  end

  test "진짜 클라이언트와 스텁으로 3단계 검사를 통과한다" do
    # ACC-002 — 스텁 응답으로 통과(PRD 12.6)
    stub_instagram(:get, "v27.0/me", json: account_info)
    stub_instagram(:get, "v27.0/#{ConnectionTestData::ACCOUNT_ID}/media", json: { "data" => [ { "id" => "m1" } ] })
    stub_instagram(:get, "v27.0/m1/comments", json: { "data" => [] })
    check = build_running_check

    result = InstagramConnections::VerifyService.new(check: check).call

    assert_equal "passed", check.reload.state
    assert_equal 1, InstagramConnection.count
    assert_equal ConnectionTestData::ACCOUNT_ID, InstagramConnection.current.instagram_account_id
    assert result
  end
end
