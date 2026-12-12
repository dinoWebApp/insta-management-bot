require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Rails.cache.clear # SEC-003 로그인 시도 제한 횟수는 캐시에 저장된다
  end

  teardown do
    Rails.cache.clear
  end

  test "GET /login renders login form when not logged in" do
    get login_path # SEC-001
    assert_response :success
    assert_select "form", count: 1
    assert_select "h1", text: "로그인"
  end

  test "GET /login redirects to setup when no operator exists" do # F1 · SEC-001
    Operator.delete_all
    get login_path
    assert_response :see_other
    assert_redirected_to new_setup_path
  end

  test "GET /login redirects to root when already logged in" do
    log_in_as
    get login_path
    assert_response :see_other
    assert_redirected_to root_path
  end

  test "POST /session without any operator redirects to setup instead of rendering the login form" do # F1 · SEC-001 · SEC-002
    Operator.delete_all
    post session_path, params: { session: { login_id: "someone", password: "whatever" } }
    assert_response :see_other
    assert_redirected_to new_setup_path
    assert session[:operator_id].blank?
  end

  test "POST /session with correct credentials logs in" do
    post session_path, params: { session: { login_id: "admin", password: TEST_PASSWORD } }
    assert_response :see_other
    assert_redirected_to root_path
    assert session[:operator_id].present?
    assert_equal flash[:notice], "로그인했습니다."
  end

  test "로그인 세션 쿠키는 만료 시각이 붙어 발급된다(브라우저를 닫아도 유지 — 30일)" do
    # 세션 유지(2026-12-12 운영 실측) — 만료 없는 세션 쿠키는 앱을 닫으면 바로 로그아웃됐다
    post session_path, params: { session: { login_id: "admin", password: TEST_PASSWORD } }

    cookie = Array(response.headers["Set-Cookie"]).join("\n")
    assert_includes cookie, "_insta-management-bot_session"
    assert_match(/expires=/, cookie) # 만료 시각이 있어야 영구 쿠키다(세션 쿠키가 아니다)
  end

  test "POST /session with wrong password renders 422 without leaking account existence" do
    post session_path, params: { session: { login_id: "admin", password: "wrong-password" } }
    assert_response :unprocessable_entity
    assert_match "로그인 ID 또는 비밀번호가 올바르지 않습니다", response.body
    assert session[:operator_id].blank?

    post session_path, params: { session: { login_id: "nobody", password: "wrong-password" } }
    assert_response :unprocessable_entity
    assert_match "로그인 ID 또는 비밀번호가 올바르지 않습니다", response.body
    assert session[:operator_id].blank?
  end

  test "login clears leftover session values (session fixation)" do
    get login_path
    session[:leftover] = "x"
    post session_path, params: { session: { login_id: "admin", password: TEST_PASSWORD } }
    assert_response :see_other
    assert session[:operator_id].present?
    assert_nil session[:leftover]
  end

  test "DELETE /logout when logged in ends session" do
    log_in_as
    delete logout_path
    assert_response :see_other
    assert_redirected_to login_path
    assert session[:operator_id].blank?
  end

  test "DELETE /logout without login redirects to login" do
    delete logout_path # SEC-001
    assert_response :see_other
    assert_redirected_to login_path
  end

  test "rate limit blocks the 11th failed login attempt" do # SEC-003
    10.times do
      post session_path, params: { session: { login_id: "admin", password: "wrong-password" } }
      assert_response :unprocessable_entity
    end
    post session_path, params: { session: { login_id: "admin", password: TEST_PASSWORD } }
    assert_response :too_many_requests
    assert_match "로그인 시도가 너무 많습니다", response.body
    assert session[:operator_id].blank?
  end

  test "rate limit aggregates normalized login ids" do # SEC-003
    [ "admin", "ADMIN", " admin " ].each do |login_id|
      3.times do
        post session_path, params: { session: { login_id: login_id, password: "wrong-password" } }
        assert_response :unprocessable_entity
      end
    end
    1.times do
      post session_path, params: { session: { login_id: "admin", password: "wrong-password" } }
      assert_response :unprocessable_entity
    end
    post session_path, params: { session: { login_id: "ADMIN", password: TEST_PASSWORD } }
    assert_response :too_many_requests
  end

  test "login responses never contain the plain password" do # SEC-004
    get login_path
    assert_no_match(/#{TEST_PASSWORD}/, response.body)

    post session_path, params: { session: { login_id: "admin", password: TEST_PASSWORD } }
    assert_redirected_to root_path
    follow_redirect!
    assert_no_match(/#{TEST_PASSWORD}/, response.body)

    post session_path, params: { session: { login_id: "admin", password: "wrong-password" } }
    assert_response :unprocessable_entity
    assert_no_match(/#{TEST_PASSWORD}/, response.body)
  end
end
