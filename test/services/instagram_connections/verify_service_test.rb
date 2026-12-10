require "test_helper"

class InstagramConnections::VerifyServiceTest < ActiveSupport::TestCase
  teardown do
    travel_back
    WebMock.reset!
  end

  def build_running_check
    travel_to Time.current
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_2)
    check.save!
    check
  end

  def verify(client)
    check = build_running_check
    InstagramConnections::VerifyService.new(check: check, client: client).call
    check.reload
  end

  test "호출 순서 assigned_accounts → account_info → media_list → comments로 세 단계를 모두 통과하면 연결이 만들어진다" do
    # ACC-002
    client = ConnectionTestData::FakeInstagramClient.new
    check = verify(client)

    assert_equal [ :assigned_accounts, :account_info, :media_list, :comments ], client.calls
    assert_equal "passed", check.state
    assert_equal "passed", check.step_account
    assert_equal "passed", check.step_media
    assert_equal "passed", check.step_comments
    assert_nil check.access_token   # SEC-004 — 검사용 토큰 비움
    connection = InstagramConnection.current
    assert_equal 1, InstagramConnection.count
    assert_equal ConnectionTestData::ACCOUNT_ID, connection.instagram_account_id
    assert_equal "tester", connection.username
    assert_equal "테스터", connection.name
    assert_equal 1200, connection.followers_count
    assert_equal 34, connection.media_count
    assert_equal "0002", connection.token_last4
    assert_not_nil connection.token_issued_at
    assert_not_nil connection.connected_at
    assert_nil connection.last_error_code
    assert_nil connection.last_check_state
    assert_equal "active", connection.status
    assert_equal check.reload.instagram_connection_id, connection.id
    assert_equal 12, connection.api_usage_percent   # 가짜 클라이언트 usage
  end

  test "계정이 여러 개면 첫 번째 계정으로 검사한다" do
    # F2 — assigned_accounts에서 첫 계정 사용
    client = ConnectionTestData::FakeInstagramClient.new(
      accounts: [ { "id" => "first-account", "username" => "first" },
                  { "id" => ConnectionTestData::ACCOUNT_ID, "username" => "tester" } ]
    )
    verify(client)

    assert_equal "first-account", InstagramConnection.current.instagram_account_id
    assert_equal [ :assigned_accounts, :account_info, :media_list, :comments ], client.calls
  end

  test "할당된 계정 목록이 비어 있으면 1단계 no_account로 실패하고 연결이 없다" do
    # ACC-002 — 계정 없음
    client = ConnectionTestData::FakeInstagramClient.new(accounts: [])
    check = verify(client)

    assert_equal "failed", check.state
    assert_equal 1, check.failed_step
    assert_equal "no_account", check.error_code
    assert_equal "failed", check.step_account
    assert_equal "skipped", check.step_media
    assert_equal "skipped", check.step_comments
    assert_nil check.access_token
    assert InstagramConnection.none?
  end

  test "첫 항목에 id가 없으면 no_account로 실패한다" do
    # ACC-002 — 경계
    client = ConnectionTestData::FakeInstagramClient.new(accounts: [ { "username" => "no-id" } ])
    check = verify(client)

    assert_equal "no_account", check.error_code
    assert_equal 1, check.failed_step
    assert InstagramConnection.none?
  end

  test "단계별 오류를 올바른 오류 코드로 기록하고 연결을 만들지 않는다" do
    # ACC-002·10.1.1 오류 분류
    cases = [
      [ Instagram::InvalidTokenError.new("stub", code: 190), "invalid_token" ],
      [ Instagram::AccountTypeError.new("stub", code: 10), "account_type" ],
      [ Instagram::PermissionDeniedError.new("stub", code: 10), "permission_denied" ],
      [ Instagram::RateLimitError.new("stub", code: 4), "rate_limited" ],
      [ Instagram::AccountRestrictedError.new("stub", code: 368), "account_restricted" ],
      [ Instagram::ApiError.new("stub", code: 999), "temporary" ]
    ]
    cases.each do |error, expected_code|
      check = verify(ConnectionTestData::FakeInstagramClient.new(fail_with: error))

      assert_equal "failed", check.state
      assert_equal expected_code, check.error_code
      assert_equal 1, check.failed_step
      assert_equal "skipped", check.step_media
      assert_nil check.access_token   # SEC-004 — 실패해도 검사용 토큰 비움
    end
    assert InstagramConnection.none?
  end

  test "2단계에서 실패하면 1단계만 passed다" do
    # ACC-002 — 단계별 마감
    client = ConnectionTestData::FakeInstagramClient.new(
      fail_with: Instagram::RateLimitError.new("stub", code: 4), fail_on: :media_list
    )
    check = verify(client)

    assert_equal %w[passed failed skipped], [ check.step_account, check.step_media, check.step_comments ]
    assert_equal 2, check.failed_step
    assert_equal "rate_limited", check.error_code
    assert InstagramConnection.none?
  end

  test "3단계에서 실패하면 1·2단계는 passed다" do
    # ACC-002 — 단계별 마감
    client = ConnectionTestData::FakeInstagramClient.new(
      fail_with: Instagram::RateLimitError.new("stub", code: 4), fail_on: :comments
    )
    check = verify(client)

    assert_equal %w[passed passed failed], [ check.step_account, check.step_media, check.step_comments ]
    assert_equal 3, check.failed_step
    assert_equal "rate_limited", check.error_code
    assert InstagramConnection.none?
  end

  test "계정 제한(368) 실패는 계정 제한 안내를 기록한다" do
    # RPL-010 — 계정 제한은 재시도 금지 안내
    check = verify(ConnectionTestData::FakeInstagramClient.new(
      fail_with: Instagram::AccountRestrictedError.new("stub", code: 368)
    ))

    assert_equal "failed", check.state
    assert_equal "account_restricted", check.error_code
    assert_equal InstagramConnectionCheck::ERROR_GUIDES.fetch("account_restricted"), check.error_message
    assert_nil check.access_token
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
    # 10.3 — 잡이 상한 있게 재시도한다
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
    assert_equal [ :assigned_accounts, :account_info, :media_list, :comments ], client.calls

    client2 = ConnectionTestData::FakeInstagramClient.new
    InstagramConnections::VerifyService.new(check: check, client: client2).call
    assert_empty client2.calls
  end

  test "검사가 실패해도 기존 연결은 그대로고 연결은 1행이다" do
    # ACC-007 — 실패한 새 토큰은 기존 연결을 대체하지 않는다
    existing = create_connection!
    client = ConnectionTestData::FakeInstagramClient.new(
      fail_with: Instagram::InvalidTokenError.new("stub", code: 190)
    )
    check = build_running_check
    InstagramConnections::VerifyService.new(check: check, client: client).call

    assert_equal 1, InstagramConnection.count
    assert_equal existing.reload.id, InstagramConnection.current.id
    assert_equal "0001", InstagramConnection.current.token_last4
    assert_equal "active", InstagramConnection.current.status
  end

  test "검사에 성공하면 기존 연결이 새 토큰·계정 정보로 교체된다" do
    # ACC-001 — 연결은 1행, 검사 통과 토큰으로 교체
    create_connection!(username: "old", token_issued_at: 60.days.ago)
    client = ConnectionTestData::FakeInstagramClient.new(
      accounts: [ { "id" => ConnectionTestData::ACCOUNT_ID, "username" => "renewed" } ]
    )
    check = build_running_check
    InstagramConnections::VerifyService.new(check: check, client: client).call

    connection = InstagramConnection.current
    assert_equal 1, InstagramConnection.count
    assert_equal "renewed", connection.username
    assert_equal "0002", connection.token_last4
    assert_in_delta Time.current.to_i, connection.token_issued_at.to_i, 5
    assert_nil connection.last_check_state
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

  test "검사에 쓴 토큰 원문이 오류 메시지·검사 기록에 남지 않는다" do
    # SEC-004
    check = verify(ConnectionTestData::FakeInstagramClient.new(
      fail_with: Instagram::InvalidTokenError.new("stub", code: 190)
    ))

    assert_not_includes check.error_message.to_s, ConnectionTestData::FAKE_TOKEN_2
    assert_nil check.access_token
    assert_equal "0002", check.token_last4   # 마지막 4자리만 남는다
  end

  test "진짜 클라이언트와 스텁 응답으로 3단계 검사를 통과한다" do
    # ACC-002 — 스텁 응답으로 통과(PRD 12.6 — 외부 API 실호출 없음)
    stub_instagram(:get, "v27.0/me/assigned_instagram_accounts",
                   json: assigned_accounts)
    stub_instagram(:get, "v27.0/#{ConnectionTestData::ACCOUNT_ID}", json: account_info)
    stub_instagram(:get, "v27.0/#{ConnectionTestData::ACCOUNT_ID}/media", json: { "data" => [ { "id" => "m1" } ] })
    stub_instagram(:get, "v27.0/m1/comments", json: { "data" => [] })
    check = build_running_check

    InstagramConnections::VerifyService.new(check: check).call

    assert_equal "passed", check.reload.state
    assert_equal 1, InstagramConnection.count
    assert_equal ConnectionTestData::ACCOUNT_ID, InstagramConnection.current.instagram_account_id
  end
end
