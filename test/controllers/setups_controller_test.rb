require "test_helper"

class SetupsControllerTest < ActionDispatch::IntegrationTest
  def setup
    Rails.cache.clear # SEC-003 시도 제한 집계 초기화
    Operator.delete_all # '운영자 없음' 상태에서 시작(SEC-002) — 필요한 테스트는 ensure_admin!로 다시 만든다
  end

  teardown do
    Rails.cache.clear
  end

  test "GET /setup/new renders when no operator exists" do
    get new_setup_path
    assert_response :success
    assert_select "h1", text: "최초 설정"
  end

  test "POST /setup creates the first operator and logs in" do # SEC-002
    post setup_path, params: { operator: { login_id: "owner", password: TEST_PASSWORD, password_confirmation: TEST_PASSWORD } }
    assert_response :see_other
    assert_redirected_to root_path
    assert_equal 1, Operator.count
    assert session[:operator_id].present?
    assert_equal flash[:notice], "관리자 계정을 만들었습니다."
  end

  test "POST /setup rejects a 9-character password" do
    post setup_path, params: { operator: { login_id: "owner", password: "9charpass", password_confirmation: "9charpass" } }
    assert_response :unprocessable_entity
    assert_equal 0, Operator.count
    assert_match "10자 이상", response.body
  end

  test "POST /setup rejects mismatched password confirmation" do
    post setup_path, params: { operator: { login_id: "owner", password: TEST_PASSWORD, password_confirmation: "other-password" } }
    assert_response :unprocessable_entity
    assert_equal 0, Operator.count
  end

  test "setup is closed once an operator exists" do # SEC-002
    ensure_admin!
    assert_equal 1, Operator.count

    get new_setup_path
    assert_response :see_other
    assert_redirected_to login_path

    post setup_path, params: { operator: { login_id: "second", password: TEST_PASSWORD, password_confirmation: TEST_PASSWORD } }
    assert_response :see_other
    assert_redirected_to login_path
    assert_equal 1, Operator.count
  end

  test "unique constraint blocks a concurrent setup attempt" do # SEC-002 — exists? 경합에서 유니크 제약이 최후 방어
    ensure_admin!
    assert_equal 1, Operator.count
    # minitest 6에는 minitest/mock이 없어 클래스 메서드를 직접 잠깐 교체한다(동시 요청 경합 재현).
    Operator.singleton_class.alias_method :original_exists?, :exists?
    Operator.singleton_class.define_method(:exists?) { false }
    begin
      post setup_path, params: { operator: { login_id: "second", password: TEST_PASSWORD, password_confirmation: TEST_PASSWORD } }
    ensure
      Operator.singleton_class.alias_method :exists?, :original_exists?
      Operator.singleton_class.remove_method :original_exists?
    end
    assert_response :see_other
    assert_redirected_to login_path
    assert_equal 1, Operator.count
  end

  private

  # delete_all 뒤 '운영자 있음' 상태를 만든다(픽스처 운영자와 같은 login_id).
  def ensure_admin!
    Operator.create!(login_id: "admin", password: TEST_PASSWORD, singleton_key: 0)
  end
end
