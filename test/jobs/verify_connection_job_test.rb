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

  test "검사 3단계가 통과하면 LearnToneJob을 정확히 1건 큐잉한다" do
    # LRN-006 — 연결 직후 1회 학습. 잡은 큐잉만 하고 여기서 외부 호출은 없다(테스트 어댑터)
    travel_to Time.current
    stub_verify_success
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1)
    check.save!

    assert_enqueued_with(job: LearnToneJob) do
      VerifyConnectionJob.perform_now(check.id)
    end
    assert_equal "passed", check.reload.state
    assert_equal 1, learn_tone_jobs.size # 정확히 1건 — 중복 학습 금지
  end

  test "검사가 실패하면 LearnToneJob을 큐잉하지 않는다" do
    # LRN-006 — 토큰 무효 등 실패 시 학습하지 않는다
    travel_to Time.current
    stub_instagram(:get, "v27.0/me/assigned_instagram_accounts", json: { "data" => [] }) # 계정 없음 → 실패
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1)
    check.save!

    assert_nothing_raised { VerifyConnectionJob.perform_now(check.id) }
    assert_equal "failed", check.reload.state
    assert_equal 0, learn_tone_jobs.size
  end

  test "일시 오류로 재시도한 뒤 통과해도 LearnToneJob은 1건이다" do
    # LRN-006 — 재시도를 거쳐도 학습 잡은 연결 직후 1회(멱등)
    travel_to Time.current
    WebMock.stub_request(:get, %r{\Ahttps://graph\.facebook\.com/v27\.0/me/assigned_instagram_accounts(\?.*)?\z}).to_timeout
    check = InstagramConnectionCheck.build_for_token(ConnectionTestData::FAKE_TOKEN_1)
    check.save!

    VerifyConnectionJob.perform_now(check.id)   # 1차 시도 — 일시 오류, 재시도 예약
    assert check.reload.running?

    stub_verify_success                         # 재시도 때는 통과한다
    retried = ActiveJob::Base.deserialize(ActiveJob::Base.queue_adapter.enqueued_jobs.last)
    retried.perform_now
    assert_equal "passed", check.reload.state
    assert_equal 1, learn_tone_jobs.size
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

  private

  # 검사 3단계(계정 정보 → 게시글 목록 → 댓글 조회)를 모두 통과시키는 가짜 응답(PRD 12.6 — 실호출 금지)
  def stub_verify_success
    stub_instagram(:get, "v27.0/me/assigned_instagram_accounts", json: ConnectionTestData.assigned_accounts)
    stub_instagram(:get, "v27.0/#{ConnectionTestData::ACCOUNT_ID}", json: ConnectionTestData.account_info)
    stub_instagram(:get, "v27.0/#{ConnectionTestData::ACCOUNT_ID}/media", json: { "data" => [ { "id" => "m1" } ] })
    stub_instagram(:get, "v27.0/m1/comments", json: { "data" => [ { "id" => "c1" } ] })
  end

  # 테스트 어댑터 큐에 쌓인 LearnToneJob 대기 건수
  def learn_tone_jobs
    ActiveJob::Base.queue_adapter.enqueued_jobs.select { |job| job[:job] == LearnToneJob }
  end
end
