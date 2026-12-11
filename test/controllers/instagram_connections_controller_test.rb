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

  test "연결 전 show는 Unified Login 절차 안내와 비밀번호형 토큰 입력란을 보여준다" do
    # F2 · 9.5
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "연결된 인스타그램 계정이 없습니다", response.body
    assert_match "API setup with Unified login", response.body
    assert_match "instagram_basic", response.body
    assert_match "instagram_manage_comments", response.body
    assert_match "Instagram Tester", response.body
    assert_match "비즈니스 포트폴리오", response.body
    assert_no_match(/instagram_business/, response.body)
    assert_select "input[type=password][name='instagram_connection_check[access_token]']"
    assert_match "연결 안 됨", response.body
    assert_no_match(/IGAAfake/, response.body) # SEC-004
  end

  test "연결 전 절차 안내에 테스터 초대 탭 안내와 비즈니스 Facebook 로그인 문구가 있다" do
    # DSH-004 · 9.5
    log_in_as
    get instagram_connection_path
    assert_response :success
    assert_match "테스터 초대", response.body
    assert_match "대기 중인 초대가 있을 때만", response.body
    assert_match "비즈니스 Facebook 로그인", response.body
    assert_match "Instagram API(통합 로그인)", response.body
  end

  test "빈 토큰 제출은 422로 검사도 잡도 만들지 않는다" do
    # ACC-002 · SEC-004
    log_in_as
    assert_enqueued_jobs 0 do
      post instagram_connection_path, params: { instagram_connection_check: { access_token: "  " } }
    end
    assert_response :unprocessable_entity
    assert_match "액세스 토큰을 입력해 주세요.", response.body
    assert_equal 0, InstagramConnectionCheck.count
  end

  test "유효한 토큰 제출은 검사 잡을 큐잉하고 연결을 만들지 않은 채 리다이렉트한다" do
    # ACC-002 — 저장하면 즉시 자동 검사
    log_in_as
    assert_enqueued_with(job: VerifyConnectionJob) do
      post instagram_connection_path, params: { instagram_connection_check: { access_token: FAKE_TOKEN } }
    end
    assert_response :see_other
    assert_redirected_to instagram_connection_path
    assert_equal "연결을 검사하고 있습니다. 잠시 후 결과가 표시됩니다.", flash[:notice]
    check = InstagramConnectionCheck.order(:id).last
    assert_equal "running", check.state
    assert_equal "0001", check.token_last4
    assert_nil InstagramConnection.current   # 통과 전에는 연결을 만들지 않는다(ACC-007)
  end

  test "진행 중인 검사가 있으면 재제출을 거부한다" do
    # 10.3 — 동시 검사 방지(멱등성)
    log_in_as
    create_check!
    assert_enqueued_jobs 0 do
      post instagram_connection_path, params: { instagram_connection_check: { access_token: FAKE_TOKEN } }
    end
    assert_response :unprocessable_entity
    assert_match "이미 진행 중인 검사가 있습니다", response.body
    assert_equal 1, InstagramConnectionCheck.count
  end

  test "끊긴 running 검사는 실패로 마감한 뒤 새 검사를 받는다" do
    # 10.3 — 끊긴 검사 마감
    log_in_as
    stale = create_check!
    stale.update_column(:started_at, 11.minutes.ago)
    post instagram_connection_path, params: { instagram_connection_check: { access_token: FAKE_TOKEN } }
    assert_response :see_other
    assert_equal 2, InstagramConnectionCheck.count
    assert_equal "failed", stale.reload.state
    assert InstagramConnectionCheck.where(state: "running").exists?
  end

  test "검사 중 show는 진행 안내와 자동 새로고침을 보여준다" do
    # F2
    log_in_as
    create_check!
    get instagram_connection_path
    assert_response :success
    assert_match "검사 중", response.body
    assert_select "meta[http-equiv=refresh][content='2']"
    assert_no_match(/IGAAfake/, response.body) # SEC-004
  end

  test "실패한 검사 결과는 해결 안내를 보여주고 자동 새로고침은 없다" do
    # F2 — 실패 사유·해결 방법 표시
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

  test "no_account 검사 실패는 계정 연결 안내를 표시한다" do
    # F2 — 계정 없음 결과
    log_in_as
    create_check!(state: "failed", step_account: "failed", step_media: "skipped", step_comments: "skipped",
                  failed_step: 1, error_code: "no_account",
                  error_message: InstagramConnectionCheck::ERROR_GUIDES.fetch("no_account"), access_token: nil)
    get instagram_connection_path
    assert_response :success
    assert_match "Instagram Tester", response.body
    assert_match "초대", response.body
  end

  test "account_restricted 검사 실패는 계정 제한 안내를 표시한다" do
    # RPL-010 — 계정 제한 결과 안내
    log_in_as
    create_check!(state: "failed", step_account: "passed", step_media: "passed", step_comments: "failed",
                  failed_step: 3, error_code: "account_restricted",
                  error_message: InstagramConnectionCheck::ERROR_GUIDES.fetch("account_restricted"), access_token: nil)
    get instagram_connection_path
    assert_response :success
    assert_match "계정이 제한", response.body
  end

  test "연결 있음 show는 계정 정보·마지막 확인·지금 확인·연결 해제를 보여준다" do
    # 9.5 · SEC-004
    log_in_as
    create_connection!
    get instagram_connection_path
    assert_response :success
    assert_match "@tester", response.body
    assert_match "마지막 확인", response.body
    assert_match "확인 이력 없음", response.body
    assert_select "form[action=?]", check_instagram_connection_path
    assert_match "지금 확인", response.body
    assert_match "연결 해제", response.body
    assert_match "해제할까요?", response.body
    assert_match "정상", response.body # 배지(8.2 지금 판정)
    # 옛 계약 문구는 없다(ACC-003 — 자동 갱신 없음)
    assert_no_match(/지금 갱신/, response.body)
    assert_no_match(/만료까지/, response.body)
    assert_no_match(/마지막 갱신/, response.body)
    assert_no_match(/발급·갱신 후 24시간/, response.body)
    assert_no_match(/IGAAfake/, response.body) # SEC-004
    assert_match "••••0001", response.body      # 마지막 4자리만 표시
  end

  test "마지막 확인이 실패면 확인 실패 배지와 안내를 보여준다" do
    # 8.2 · ACC-004 — 지금 판정값(저장 status가 아닌 computed_status)
    log_in_as
    create_connection!(status: "active", last_check_state: "failed",
                       last_check_error_code: "temporary", last_check_error_message: "일시 오류입니다.")
    get instagram_connection_path
    assert_response :success
    assert_match "확인 실패", response.body
    assert_match "연결 확인에 실패했습니다", response.body
    assert_match "일시 오류입니다.", response.body
  end

  test "오류 코드가 있으면 오류 배지와 안내·오류 메시지를 보여준다" do
    # 8.2 · ACC-004
    log_in_as
    create_connection!(status: "active", last_error_code: "190", last_error_message: "토큰이 유효하지 않습니다")
    get instagram_connection_path
    assert_response :success
    assert_match "오류", response.body
    assert_match "연결에 문제가 있습니다. 봇을 멈췄습니다.", response.body
    assert_match "토큰이 유효하지 않습니다", response.body
  end

  test "확인 실패와 오류가 모두 있으면 오류를 우선한다" do
    # 8.2 — 우선순위 오류 > 확인 실패
    log_in_as
    create_connection!(status: "active", last_error_code: "190", last_error_message: "토큰이 유효하지 않습니다",
                       last_check_state: "failed", last_check_error_code: "temporary", last_check_error_message: "일시 오류입니다.")
    get instagram_connection_path
    assert_response :success
    assert_match "연결에 문제가 있습니다. 봇을 멈췄습니다.", response.body
    assert_no_match(/다음 검사 때 다시 시도합니다/, response.body)
  end

  test "지금 확인은 확인 잡을 큐잉하고 checking=1로 리다이렉트한다" do
    # ACC-003 — 하루 2회 확인 + '지금 확인'
    log_in_as
    create_connection!
    assert_enqueued_with(job: CheckInstagramConnectionJob) do
      post check_instagram_connection_path
    end
    assert_response :see_other
    assert_redirected_to instagram_connection_path(checking: "1")
    assert_equal "연결을 확인하고 있습니다. 잠시 후 결과가 표시됩니다.", flash[:notice]

    get instagram_connection_path(checking: "1")   # 리다이렉트 뒤 화면 — 자동 새로고침
    assert_response :success
    assert_select "meta[http-equiv=refresh]"
  end

  test "연결이 없어도 지금 확인 요청은 가능하다" do
    # ACC-003 — 잡이 아무 일도 하지 않는다(멱등)
    log_in_as
    assert_enqueued_with(job: CheckInstagramConnectionJob) do
      post check_instagram_connection_path
    end
    assert_response :see_other
    assert_redirected_to instagram_connection_path(checking: "1")
  end

  test "DELETE는 연결과 검사 기록을 지우고 봇을 멈춘다" do
    # ACC-005·ACC-006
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

  test "연결이 없는 DELETE는 안내와 함께 리다이렉트한다" do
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
