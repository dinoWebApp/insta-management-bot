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
