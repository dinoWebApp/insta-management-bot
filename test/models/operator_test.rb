require "test_helper"

class OperatorTest < ActiveSupport::TestCase
  teardown { WebMock.reset! }

  test "두 번째 운영자는 저장할 수 없다" do
    # SEC-002
    error = assert_raises(ActiveRecord::RecordNotUnique) do
      Operator.create!(login_id: "other", password: TEST_PASSWORD)
    end
    assert_not_nil error
  end

  test "로그인 ID는 저장 전에 공백 제거·소문자화된다" do
    # SEC-002 — 정규화
    operator = Operator.new(login_id: "  NewAdmin  ", password: TEST_PASSWORD)
    operator.validate
    assert_equal "newadmin", operator.login_id
  end

  test "대소문자만 다른 로그인 ID는 중복으로 저장 실패한다" do
    # SEC-002
    operator = Operator.new(login_id: "ADMIN", password: TEST_PASSWORD)
    assert_not operator.valid?
    assert operator.errors.of_kind?(:login_id, :taken)
  end

  test "로그인 ID 길이는 3~32자다" do
    # SEC-002 — 길이 검증
    assert_not Operator.new(login_id: "ab", password: TEST_PASSWORD).valid?
    assert Operator.new(login_id: "abc", password: TEST_PASSWORD).valid?
    assert Operator.new(login_id: "a" * 32, password: TEST_PASSWORD).valid?
    assert_not Operator.new(login_id: "a" * 33, password: TEST_PASSWORD).valid?
  end

  test "비밀번호는 생성 시 10자 이상이어야 한다" do
    # SEC-002 — 비밀번호 길이
    assert_not Operator.new(login_id: "shortpw", password: "9" * 9).valid?
    assert Operator.new(login_id: "tenpw10", password: "a" * 10).valid?
  end

  test "수정할 때는 비밀번호 없이도 저장할 수 있다" do
    # SEC-002 — 수정 시 비밀번호 생략
    operator = operators(:admin)
    operator.update!(login_id: "admin")
    assert operator.persisted?
  end

  test "authenticate는 맞는 비밀번호만 통과시킨다" do
    # SEC-002 — 인증
    operator = operators(:admin)
    assert operator.authenticate(TEST_PASSWORD)
    assert_not operator.authenticate("wrong-password")
  end

  test "password_digest에 평문 비밀번호가 저장되지 않는다" do
    # SEC-004
    digest = Operator.where(login_id: "admin").pick(:password_digest)
    assert_not_includes digest, TEST_PASSWORD
    assert_not_equal TEST_PASSWORD, digest
  end
end
