# frozen_string_literal: true

require "test_helper"

class CollectCommentsJobTest < ActiveJob::TestCase
  setup do
    travel_to Time.current
    @connection = create_connection!
    @state = CollectionState.current
  end

  teardown do
    travel_back
    WebMock.reset!
    BotSetting.current.update!(enabled: false)
  end

  test "잡은 재시도 설정이 없다 — 다음 주기가 다시 시도한다" do
    # COL-004·COL-009 · PRD 10.3 — 재시도 상한
    assert_empty CollectCommentsJob.retry_on
  end

  test "정상 주기 — 게시글 목록 스텁 응답으로 주기를 마치고 성공 시각을 남긴다" do
    # COL-001 — 정상(진짜 클라이언트 + WebMock 스텁, PRD 12.6)
    stub_instagram(:get, "v27.0/#{CollectionTestData.account_id}/media",
                   json: { "data" => [] })

    assert_nothing_raised { CollectCommentsJob.perform_now }

    assert_equal Time.current, @state.reload.last_success_at
    assert_not BotSetting.current.enabled? # 봇이 꺼져 있어도 수집한다(COL-001)
  end

  test "호출 한도 초과 — 예외가 밖으로 나오지 않고 멈춤 상태가 된다" do
    # COL-004 — 예외(진짜 클라이언트)
    stub_instagram(:get, "v27.0/#{CollectionTestData.account_id}/media", status: 400,
                   json: { "error" => { "message" => "rate limit", "type" => "OAuthException", "code" => 4 } })

    assert_nothing_raised { CollectCommentsJob.perform_now }

    assert @state.reload.paused_until.present?
    assert_equal "rate_limited", @state.pause_reason
    assert_empty enqueued_jobs # 재시도도 연결 확인 요청도 하지 않는다
  end

  test "일시 오류 3회 연속 — 3회째에 15분 멈춤과 연결 확인 잡 1건을 큐에 넣는다" do
    # COL-009 — 경계(3회)·2회까지는 넣지 않음
    stub_instagram(:get, "v27.0/#{CollectionTestData.account_id}/media", status: 500,
                   json: { "error" => { "message" => "temporary", "type" => "Exception", "code" => 1 } })

    CollectCommentsJob.perform_now
    travel 1.minute
    CollectCommentsJob.perform_now

    assert_equal 2, @state.reload.consecutive_failures
    assert_empty enqueued_jobs # 2회까지는 연결 확인을 요청하지 않는다

    travel 1.minute
    assert_enqueued_with(job: CheckInstagramConnectionJob) do
      CollectCommentsJob.perform_now # 3회째 — 멈춤과 함께 연결 확인을 1건 큐에 넣는다
    end

    assert_equal 3, @state.reload.consecutive_failures
    assert_equal Time.current + 15.minutes, @state.paused_until # 3회째 시각 + 15분
    assert_equal "connection_error", @state.pause_reason
  end

  test "연결이 오류면 API를 호출하지 않고 끝낸다" do
    # ACC-005 — 시작 가드(진짜 클라이언트 경계)
    @connection.update!(status: "error", last_error_code: "190")

    assert_nothing_raised { CollectCommentsJob.perform_now }

    assert_not_requested(:get, %r{\Ahttps://graph\.facebook\.com})
    assert_nil @state.reload.last_success_at
  end
end
