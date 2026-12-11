require "test_helper"

class LoginRequiredTest < ActionDispatch::IntegrationTest
  setup do
    Rails.cache.clear # SEC-003 시도 제한 집계 초기화
  end

  teardown do
    Rails.cache.clear
  end
  test "unauthenticated requests redirect to login without side effects" do # SEC-001
    InstagramConnectionCheck.delete_all

    get root_path
    assert_redirected_to login_path

    get instagram_connection_path
    assert_redirected_to login_path

    post instagram_connection_path, params: { instagram_connection_check: { access_token: "IGAAfake-token-0001" } }
    assert_redirected_to login_path

    assert_enqueued_jobs 0 do
      post check_instagram_connection_path
      assert_redirected_to login_path

      delete instagram_connection_path
      assert_redirected_to login_path

      delete logout_path
      assert_redirected_to login_path
    end

    assert_equal 0, InstagramConnectionCheck.count # 요청이 처리되지 않았다
  end

  test "관리자가 없는 비로그인 접근은 최초 설정 화면으로 보내고 로그인 알림을 띄우지 않는다" do # SEC-001·002 · F1
    Operator.delete_all
    InstagramConnectionCheck.delete_all

    get root_path
    assert_redirected_to new_setup_path
    follow_redirect!
    assert_response :success
    assert_no_match(/로그인이 필요합니다/, response.body)

    get login_path
    assert_response :see_other
    assert_redirected_to new_setup_path

    get instagram_connection_path
    assert_redirected_to new_setup_path
  end

  test "관리자가 없어도 GET /setup/new는 순환 리다이렉트 없이 200으로 렌더링된다" do # F1 · SEC-002
    Operator.delete_all
    get new_setup_path
    assert_response :success
    assert_select "h1", text: "최초 설정"
  end

  test "관리자가 없는 비로그인 POST /instagram_connection은 설정 화면으로 보내고 연결을 만들지 않는다" do # SEC-001 · ACC-002
    Operator.delete_all
    InstagramConnection.delete_all

    post instagram_connection_path, params: { instagram_connection_check: { access_token: FAKE_TOKEN_1 } }
    assert_redirected_to new_setup_path

    assert_enqueued_jobs 0 # 연결 검사 잡이 큐에 들어가지 않는다
    assert_equal 0, InstagramConnection.count # 연결 행이 만들어지지 않았다
  end

  test "관리자가 없는 비로그인 로그아웃은 로그인을 거쳐 최종적으로 설정 화면에 닿는다" do # F1 · SEC-001
    Operator.delete_all

    delete logout_path
    assert_redirected_to login_path

    follow_redirect!
    assert_redirected_to new_setup_path # 2-hop: /login → /setup/new
    follow_redirect!
    assert_response :success
    assert_select "h1", text: "최초 설정"
  end

  test "health check is public" do
    get rails_health_check_path
    assert_response :success
  end

  test "after login the connection screens are reachable" do # SEC-001
    log_in_as
    get root_path
    assert_response :success
    get instagram_connection_path
    assert_response :success
  end

  test "nav shows instagram connection link and logout button when logged in" do
    log_in_as
    get root_path
    assert_response :success
    assert_select "nav a[href=?]", instagram_connection_path, text: "인스타그램 연결"
    assert_select "form[action=?]", logout_path
  end
end
