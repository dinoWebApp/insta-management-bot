require "test_helper"

class VerifyConnectionJobTest < ActiveJob::TestCase
  teardown { WebMock.reset! }

  test "검사 id로 잡을 큐에 넣을 수 있다" do
    # ACC-002
    travel_to Time.current
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1)
    check.save!

    assert_enqueued_jobs(1) { VerifyConnectionJob.perform_later(check.id) }
  end

  test "없는 검사 id로 실행해도 오류가 나지 않는다" do
    # 10.3 — 멱등성
    assert_nothing_raised { VerifyConnectionJob.perform_now(0) }
  end

  test "일시 오류는 30초 뒤 1회 재시도하고, 재시도 실패 시 검사를 실패로 마감한다" do
    # 10.3 — 재시도 상한
    travel_to Time.current
    WebMock.stub_request(:get, %r{\Ahttps://graph\.facebook\.com/v27\.0/me/assigned_instagram_accounts(\?.*)?\z}).to_timeout
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1)
    check.save!

    VerifyConnectionJob.perform_now(check.id)   # 1차 시도 — 실패, 재시도 예약
    assert_equal 1, ActiveJob::Base.queue_adapter.enqueued_jobs.size
    assert check.reload.running?

    retried = ActiveJob::Base.deserialize(ActiveJob::Base.queue_adapter.enqueued_jobs.last)
    retried.perform_now   # 2차 시도 — 상한 도달
    assert_not check.reload.running?
    assert_equal "temporary", check.error_code
    assert_nil check.access_token
  end

  test "분류 밖 오류도 오류를 던지지 않고 검사를 실패로 마감한다" do
    # 10.3
    travel_to Time.current
    WebMock.stub_request(:get, %r{\Ahttps://graph\.facebook\.com/v27\.0/me/assigned_instagram_accounts(\?.*)?\z}).to_raise(ArgumentError)
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1)
    check.save!

    assert_nothing_raised { VerifyConnectionJob.perform_now(check.id) }
    assert_equal "failed", check.reload.state
    assert_equal "temporary", check.error_code
    assert_nil check.access_token
  end

  test "record_transient_failure는 이미 끝난 검사를 덮어쓰지 않는다" do
    # 10.3 — 멱등성
    travel_to Time.current
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1)
    check.save!
    check.pass!
    job = VerifyConnectionJob.new
    job.arguments = [ check.id ]

    job.record_transient_failure

    assert_equal "passed", check.reload.state
    assert_nil check.error_code
  end
end
