require "test_helper"

class CheckInstagramConnectionJobTest < ActiveJob::TestCase
  teardown do
    travel_back
    WebMock.reset!
    BotSetting.current.update!(enabled: false)
  end

  test "연결이 없으면 아무 것도 하지 않는다" do
    # ACC-003 — 멱등성
    assert_nothing_raised { CheckInstagramConnectionJob.perform_now }
    assert_not_requested(:get, %r{\Ahttps://graph\.facebook\.com})
  end

  test "연결이 있으면 스텁 응답으로 연결 확인에 성공한다" do
    # ACC-003 — 성공(PRD 12.6 — 외부 API 실호출 없음)
    travel_to Time.current
    stub_instagram(:get, "v27.0/me/assigned_instagram_accounts",
                   json: assigned_accounts)
    stub_instagram(:get, "v27.0/#{ConnectionTestData::ACCOUNT_ID}", json: account_info)
    create_connection!

    assert_nothing_raised { CheckInstagramConnectionJob.perform_now }

    connection = InstagramConnection.current.reload
    assert_equal "success", connection.last_check_state
    assert_equal "active", connection.status
    assert_equal 1, InstagramConnection.count
  end

  test "확인 도중 연결이 지워지면 RecordNotFound를 조용히 마감한다" do
    # 10.3 — 멱등성
    raise_current = -> { raise ActiveRecord::RecordNotFound }
    override_singleton(InstagramConnection, :current, raise_current) do
      assert_nothing_raised { CheckInstagramConnectionJob.perform_now }
    end
  end

  test "분류 밖 오류는 보고만 하고 조용히 마감한다" do
    # 10.3 — DB 오류 등: Rails.error.report 후 예외를 내보내지 않는다
    raise_db_error = -> { raise ActiveRecord::StatementInvalid, "db error" }
    override_singleton(InstagramConnection, :current, raise_db_error) do
      reported = []
      record_report = lambda { |*_args, **kwargs|
        reported << { handled: kwargs[:handled], severity: kwargs[:severity] }
      }
      override_singleton(Rails.error, :report, record_report) do
        assert_nothing_raised { CheckInstagramConnectionJob.perform_now }
      end
      assert_equal 1, reported.size
      assert_equal({ handled: true, severity: :error }, reported.first)
    end
  end

  private

  # minitest 6에는 Object#stub이 없어 싱글턴 메서드를 임시 교체한다
  def override_singleton(klass, name, implementation = nil, &block)
    original = klass.method(name)
    implementation ||= block
    klass.define_singleton_method(name, implementation)
    yield
  ensure
    klass.define_singleton_method(name, original)
  end

  test "확인 오류는 서비스가 기록하므로 잡은 재시도하지 않는다" do
    # ACC-005·10.3 — 토큰 무효 → 연결 error + 봇 정지, 잡 재시도 없음
    travel_to Time.current
    stub_instagram(:get, "v27.0/me/assigned_instagram_accounts", status: 400,
                   json: { "error" => { "message" => "token invalid", "type" => "OAuthException", "code" => 190 } })
    create_connection!
    enable_bot!

    assert_nothing_raised { CheckInstagramConnectionJob.perform_now }

    connection = InstagramConnection.current.reload
    assert_equal "error", connection.status
    assert_equal "failed", connection.last_check_state
    assert_not BotSetting.current.enabled?
    assert_empty ActiveJob::Base.queue_adapter.enqueued_jobs
  end
end
