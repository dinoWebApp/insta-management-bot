require "test_helper"

class InstagramConnectionCheckTest < ActiveSupport::TestCase
  teardown do
    travel_back
    WebMock.reset!
  end

  test "build_for_token은 공백을 제거하고 마지막 4자리와 running 검사를 만든다" do
    # F2 — 검사 기록 생성
    travel_to Time.current
    check = InstagramConnectionCheck.build_for_token("  #{ConnectionTestData::FAKE_TOKEN_2}  ")

    assert_equal ConnectionTestData::FAKE_TOKEN_2, check.access_token
    assert_equal "0002", check.token_last4
    assert check.running?
    assert_equal "pending", check.step_account
    assert_equal "pending", check.step_media
    assert_equal "pending", check.step_comments
    assert_not_nil check.started_at
    check.save!
    assert InstagramConnectionCheck.exists?(check.id)
  end

  test "진행 중인 검사가 있으면 다른 running 검사는 저장 실패한다" do
    # 10.3 — 동시 검사 방지(멱등성)
    travel_to Time.current
    InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1).save!

    second = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_2)
    assert_not second.save
    assert_includes second.errors.full_messages.join, "이미 진행 중인 검사가 있습니다"
  end

  test "10분보다 오래된 running 검사는 새 검사를 막지 않는다" do
    # 10.3 — 끊긴 검사 무시
    travel_to Time.current
    InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1).save!
    travel 11.minutes

    assert InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_2).save
  end

  test "token_last4가 토큰과 일치하지 않으면 저장 실패한다" do
    # F2 — 토큰·마지막 4자리 일치
    travel_to Time.current
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_2)
    check.token_last4 = "9999"

    assert_not check.save
    assert check.errors.of_kind?(:token_last4, :invalid) || check.errors[:token_last4].present?
  end

  test "pass_step!과 pass!는 단계를 기록하고 검사용 토큰을 비운다" do
    # SEC-004
    travel_to Time.current
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_2)
    check.save!
    check.pass_step!(1)

    assert_equal "passed", check.step_account
    check.pass!

    assert check.finished?
    assert_equal "passed", check.state
    assert_not_nil check.finished_at
    assert_nil check.access_token
  end

  test "fail!은 실패 단계부터 뒤를 skipped로 남기고 해결 안내를 기록하며 토큰을 비운다" do
    # SEC-004 — 2단계 실패
    travel_to Time.current
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_2)
    check.save!
    check.pass_step!(1)
    check.fail!(step_number: 2, error_code: "permission_denied")

    assert_equal "passed", check.step_account
    assert_equal "failed", check.step_media
    assert_equal "skipped", check.step_comments
    assert_equal 2, check.failed_step
    assert_equal "permission_denied", check.error_code
    assert_includes check.error_message, "권한"
    assert_nil check.access_token
    assert check.finished?
  end

  test "1단계 실패와 3단계 실패의 단계 결과를 확인한다" do
    # F2 — 단계별 마감
    travel_to Time.current
    first = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1)
    first.save!
    first.fail!(step_number: 1, error_code: "invalid_token")

    assert_equal %w[failed skipped skipped], [ first.step_account, first.step_media, first.step_comments ]
    assert_equal 1, first.failed_step

    travel_to Time.current
    third = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_2)
    third.save!
    third.pass_step!(1)
    third.pass_step!(2)
    third.fail!(step_number: 3, error_code: "no_media")

    assert_equal %w[passed passed failed], [ third.step_account, third.step_media, third.step_comments ]
    assert_equal 3, third.failed_step
    assert_equal "no_media", third.error_code
  end

  test "stale?은 10분이 지난 running 검사만 true다" do
    # 10.3
    travel_to Time.current
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1)
    check.save!
    assert_not check.stale?

    travel 11.minutes
    assert check.reload.stale?
  end

  test "끝난 검사는 stale?이 false다" do
    # 10.3
    travel_to Time.current
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1)
    check.save!
    check.fail!(step_number: 1, error_code: "temporary")
    travel 11.minutes

    assert_not check.reload.stale?
  end

  test "fail_stale_running!은 오래된 running 검사만 일시 오류로 마감한다" do
    # 10.3
    travel_to Time.current
    stale = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1)
    stale.save!
    travel 11.minutes
    fresh = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_2)
    fresh.save!

    InstagramConnectionCheck.fail_stale_running!

    stale.reload
    assert_equal "failed", stale.state
    assert_equal "temporary", stale.error_code
    assert_nil stale.access_token
    fresh.reload
    assert fresh.running?
    assert_not_nil fresh.access_token
  end

  test "ERROR_GUIDES는 8종 안내를 담고 권한 문구는 새 권한 이름을 쓴다" do
    # ACC-002 — 검사 결과 안내 8종(계정 제한 포함)
    assert_equal %w[invalid_token permission_denied account_type no_account no_media rate_limited account_restricted temporary],
                 InstagramConnectionCheck::ERROR_GUIDES.keys
    assert InstagramConnectionCheck::ERROR_GUIDES.fetch("account_restricted").include?("제한")
    InstagramConnectionCheck::ERROR_GUIDES.each_value do |guide|
      assert_not guide.blank?
    end
    permission_guide = InstagramConnectionCheck::ERROR_GUIDES.fetch("permission_denied")
    assert_includes permission_guide, "instagram_basic"
    assert_includes permission_guide, "instagram_manage_comments"
    assert_no_match(/instagram_business/, permission_guide)
  end

  test "no_account 실패는 계정 연결 안내를 기록한다" do
    # F2 — 계정 없음(토큰이 인스타그램 계정에 연결되지 않음)
    travel_to Time.current
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1)
    check.save!
    check.fail!(step_number: 1, error_code: "no_account")

    assert_equal "no_account", check.error_code
    assert_equal InstagramConnectionCheck::ERROR_GUIDES.fetch("no_account"), check.error_message
    assert_includes check.error_message, "Instagram Tester"
  end

  test "current_step_number는 pending인 첫 단계 번호를 돌려준다" do
    # F2
    travel_to Time.current
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1)
    check.save!
    assert_equal 1, check.current_step_number

    check.pass_step!(1)
    assert_equal 2, check.current_step_number

    check.pass_step!(2)
    assert_equal 3, check.current_step_number
  end
end
