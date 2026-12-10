require "test_helper"

class InstagramConnectionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Rails.cache.clear # SEC-003 시도 제한 집계 초기화 — log_in_as도 create 액션을 거친다
    InstagramConnection.delete_all
    InstagramConnectionCheck.delete_all
    BotSetting.current.update!(enabled: false)
  end

  teardown do
    Rails.cache.clear
  end

  test "show before connection renders setup guide and password-type token field" do
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "연결된 인스타그램 계정이 없습니다", response.body
    assert_match "연결하기", response.body
    assert_match "전문가 계정", response.body
    assert_match "instagram_business_basic", response.body
    assert_match "instagram_business_manage_comments", response.body
    assert_select "input[type=password][name='instagram_connection_check[access_token]']"
    assert_match "연결 안 됨", response.body
    assert_no_match(/IGAAfake/, response.body) # SEC-004
  end

  test "POST with blank token renders 422 without check or job" do # SEC-001·ACC-002
    log_in_as
    assert_enqueued_jobs 0 do
      post instagram_connection_path, params: { instagram_connection_check: { access_token: "  " } }
    end
    assert_response :unprocessable_entity
    assert_match "액세스 토큰을 입력해 주세요.", response.body
    assert_equal 0, InstagramConnectionCheck.count
  end

  test "POST with valid token enqueues verification without storing a connection" do # ACC-002
    log_in_as
    assert_enqueued_with(job: VerifyConnectionJob) do
      post instagram_connection_path, params: { instagram_connection_check: { access_token: FAKE_TOKEN } }
    end
    assert_response :see_other
    assert_redirected_to instagram_connection_path
    assert_equal flash[:notice], "연결을 검사하고 있습니다. 잠시 후 결과가 표시됩니다."
    check = InstagramConnectionCheck.order(:id).last
    assert_equal "running", check.state
    assert_equal "0001", check.token_last4
    assert_nil InstagramConnection.current # 통과 전에는 연결을 만들지 않는다
  end

  test "POST while a check is running is rejected idempotently" do
    log_in_as
    create_check!
    assert_enqueued_jobs 0 do
      post instagram_connection_path, params: { instagram_connection_check: { access_token: FAKE_TOKEN } }
    end
    assert_response :unprocessable_entity
    assert_match "이미 진행 중인 검사가 있습니다", response.body
    assert_equal 1, InstagramConnectionCheck.count
  end

  test "POST after a stale running check fails it and starts a new one" do # 10.3 끊긴 검사 마감
    log_in_as
    stale = create_check!
    stale.update_column(:started_at, 11.minutes.ago)
    post instagram_connection_path, params: { instagram_connection_check: { access_token: FAKE_TOKEN } }
    assert_response :see_other
    assert_equal 2, InstagramConnectionCheck.count
    assert_equal "failed", stale.reload.state
    assert InstagramConnectionCheck.where(state: "running").exists?
  end

  test "show while running displays check-in-progress with auto refresh" do
    log_in_as
    create_check!
    get instagram_connection_path
    assert_response :success
    assert_match "검사 중", response.body
    assert_select "meta[http-equiv=refresh][content='2']"
    assert_no_match(/IGAAfake/, response.body) # SEC-004
  end

  test "show after failed check displays failure guide without refresh" do
    log_in_as
    create_check!(state: "failed", step_account: "passed", step_media: "failed", step_comments: "skipped",
                  failed_step: 2, error_code: "permission_denied", error_message: "필요한 권한이 없습니다.", access_token: nil)
    get instagram_connection_path
    assert_response :success
    assert_match "검사에 실패했습니다", response.body
    assert_match "필요한 권한이 없습니다", response.body
    assert_select "meta[http-equiv=refresh]", count: 0
    assert_no_match(/IGAAfake/, response.body) # SEC-004
  end

  test "show with active connection displays account info and actions" do
    log_in_as
    create_connection!
    get instagram_connection_path
    assert_response :success
    assert_match "@tester", response.body
    assert_match "••••0001", response.body
    assert_match "계정 정보", response.body
    assert_match "연결 교체", response.body
    assert_match "지금 갱신", response.body
    assert_match "연결 해제", response.body
    assert_match "해제할까요?", response.body
    assert_match "정상", response.body # 배지(8.2 지금 판정)
    assert_no_match(/IGAAfake/, response.body) # SEC-004
  end

  test "expiring token shows expiring badge and renewal guide" do # 8.2 지금 판정
    log_in_as
    create_connection!(status: "active", token_expires_at: 3.days.from_now)
    get instagram_connection_path
    assert_response :success
    assert_match "만료 임박", response.body
    assert_match "'지금 갱신'", response.body
  end

  test "expired token shows error badge and error notice" do # 8.2 지금 판정
    log_in_as
    create_connection!(status: "active", token_expires_at: 1.minute.ago, last_error_code: nil)
    get instagram_connection_path
    assert_response :success
    assert_match "오류", response.body
    assert_match "연결에 문제가 있습니다", response.body
  end

  test "failed refresh shows renewal failure notice" do # ACC-004
    log_in_as
    create_connection!(last_refresh_state: "failed", last_refresh_attempted_at: 1.hour.ago)
    get instagram_connection_path
    assert_response :success
    assert_match "토큰 갱신에 실패했습니다", response.body
  end

  test "connection issued less than 24 hours ago shows refresh restriction" do # ACC-003
    log_in_as
    create_connection!(token_issued_at: 1.hour.ago)
    get instagram_connection_path
    assert_response :success
    assert_match "발급·갱신 후 24시간이 지나야 갱신할 수 있습니다", response.body
  end

  test "POST refresh enqueues token refresh job" do # ACC-003
    log_in_as
    create_connection!
    assert_enqueued_with(job: RefreshInstagramTokenJob) do
      post refresh_instagram_connection_path
    end
    assert_response :see_other
    assert_redirected_to instagram_connection_path(refreshing: "1") # '지금 갱신' 직후 1회 자동 새로고침
  end

  test "DELETE disconnects, removes history and stops the bot" do # ACC-005
    log_in_as
    create_connection!
    create_check!
    BotSetting.current.update!(enabled: true)
    delete instagram_connection_path
    assert_response :see_other
    assert_redirected_to instagram_connection_path
    assert_equal 0, InstagramConnection.count
    assert_equal 0, InstagramConnectionCheck.count
    assert_not BotSetting.current.reload.enabled?
    assert_match "해제", flash[:notice]
  end

  test "DELETE without connection redirects with alert" do
    log_in_as
    delete instagram_connection_path
    assert_response :see_other
    assert_redirected_to instagram_connection_path
    assert_equal "연결된 인스타그램 계정이 없습니다.", flash[:alert]
  end

  private

  FAKE_TOKEN = "IGAAfake-token-0001"

  # 검사 기록을 만든다. access_token: nil은 '검사 후 비워진' 상태 재현으로 저장 뒤 컬럼에 직접 반영한다.
  def create_check!(token: FAKE_TOKEN, **overrides)
    check = InstagramConnectionCheck.build_for_token(token)
    check.assign_attributes(overrides.except(:access_token))
    check.save!
    if overrides.key?(:access_token)
      check.update_column(:access_token, overrides[:access_token])
    end
    check
  end
end
