# frozen_string_literal: true

require "test_helper"

class LearnToneJobTest < ActiveJob::TestCase
  ACCOUNT_ID = ConnectionTestData::ACCOUNT_ID
  SECRET_COMMENT_TEXT = "비밀스러운 방문자 문장"
  FAKE_ZAI_KEY = "fake-zai-key-for-test"

  def setup
    travel_to Time.current
    @original_z_ai = Rails.application.credentials.config[:z_ai]
    Rails.application.credentials.config[:z_ai] = { api_key: FAKE_ZAI_KEY }
    Rails.application.credentials.instance_variable_set(:@options, nil)
  end

  def teardown
    Rails.application.credentials.config[:z_ai] = @original_z_ai
    Rails.application.credentials.instance_variable_set(:@options, nil)
    WebMock.reset!
    travel_back
  end

  # 학습 데이터 1쌍이 나오도록 Instagram 응답을 스텁한다(방문자 댓글 + 계정주인 대댓글 묶음).
  def stub_learning_data
    stub_instagram(:get, "v27.0/#{ACCOUNT_ID}/media",
                   json: { "data" => [ CollectionTestData.media_item(id: "m1", comments_count: 2) ] })
    stub_instagram(:get, "v27.0/m1", json: CollectionTestData.media_item(id: "m1", comments_count: 2))
    parent = CollectionTestData.comment_item(
      id: "c1", text: SECRET_COMMENT_TEXT,
      replies: [ CollectionTestData.reply_item(id: "r1", text: "감사합니다 😊") ]
    )
    stub_instagram(:get, "v27.0/m1/comments", json: CollectionTestData.paged([ parent ]))
  end

  def stub_z_ai_success
    stub_z_ai(json: { "choices" => [ { "message" => { "content" => CollectionTestData.profile_json },
                                       "finish_reason" => "stop" } ] })
  end

  def stub_z_ai_error(code, status: 400)
    stub_z_ai(json: { "error" => { "code" => code, "message" => "오류" } }, status: status)
  end

  def setting
    BotSetting.current
  end

  def assert_failed(code)
    assert_equal "failed", setting.reload.learning_state
    assert_equal code, setting.learning_error_code
    assert_equal ToneLearnings::FAILURE_MESSAGES.fetch(code), setting.learning_error_message
  end

  test "성공하면 학습 완료 상태·학습 시각·게시글 수·7줄 프로필을 남긴다" do
    # LRN-006 — 정상
    create_connection!
    stub_learning_data
    stub_z_ai_success

    LearnToneJob.perform_now

    assert_equal "succeeded", setting.reload.learning_state
    assert_equal Time.current, setting.learned_at
    assert_equal 1, setting.learning_post_count
    assert_equal 7, setting.tone_profile.split("\n").size
    assert_nil setting.learning_error_code
    assert_nil setting.learning_error_message
    assert_equal 1, ToneExample.count
  end

  test "프로필 생성이 실패해도 학습 예시는 갱신되고 이전 프로필은 유지된다(LRN-008)" do
    # LRN-008 — 예외
    create_connection!
    setting.update!(tone_profile: "이전 말투 프로필")
    stub_learning_data
    stub_z_ai_error("1001", status: 401)

    LearnToneJob.perform_now

    assert_failed("ai_authentication")
    assert_equal "이전 말투 프로필", setting.reload.tone_profile
    assert_equal 1, ToneExample.count
    assert_equal 1, setting.learning_post_count
  end

  test "쌍이 0이면 AI를 부르지 않고 no_examples로 실패한다(LRN-004)" do
    # LRN-004 — 예외
    create_connection!
    stub_instagram(:get, "v27.0/#{ACCOUNT_ID}/media", json: { "data" => [] })

    assert_nothing_raised { LearnToneJob.perform_now }

    assert_failed("no_examples")
    assert_empty ActiveJob::Base.queue_adapter.enqueued_jobs
  end

  test "연결이 없으면 unconnected로 실패한다" do
    # ACC — 예외
    assert_nothing_raised { LearnToneJob.perform_now }
    assert_failed("unconnected")
  end

  test "연결이 '오류'면 인스타그램을 부르지 않고 connection_broken으로 실패한다" do
    # MINOR 5 · ACC-005 — 오류 연결로는 API를 호출하지 않는다(스텁 없음 — 호출이 나면 WebMock이 예외를 낸다)
    create_connection!
    InstagramConnection.current.update!(status: "error", last_error_code: "190")

    assert_nothing_raised { LearnToneJob.perform_now }

    assert_failed("connection_broken")
    assert_empty ActiveJob::Base.queue_adapter.enqueued_jobs
  end

  test "다른 학습이 진행 중이면 그대로 둔다(10분 안)" do
    # MINOR 4 · LRN-006 — 중복 실행 방지(원자적 선점). API·AI를 부르지 않는다(스텁 없음 — 호출이 나면 WebMock이 예외를 낸다)
    setting.start_learning!(at: 5.minutes.ago)

    assert_nothing_raised { LearnToneJob.perform_now }

    setting.reload
    assert_equal "running", setting.learning_state
    assert_equal 5.minutes.ago, setting.learning_started_at
    assert_nil setting.learning_error_code
    assert_empty ActiveJob::Base.queue_adapter.enqueued_jobs
  end

  test "재시도 실행(executions >= 2)은 '학습 중'이어도 이전 실행의 이어짐으로 진행한다" do
    # MINOR 4 · GEN-010 — 재시도는 선점 가드를 거치지 않는다
    create_connection!
    setting.start_learning!(at: Time.current) # 진행 중 표시가 남아 있는 상태에서 재시도가 온다
    stub_learning_data
    stub_z_ai_success

    retried = LearnToneJob.new
    retried.executions = 2
    assert_nothing_raised { retried.perform_now }

    assert_equal "succeeded", setting.reload.learning_state
  end

  test "'학습 중'이 정확히 10분이면 아직 끊긴 것이 아니고, 넘으면 진행한다(경계)" do
    # LRN-006 — 경계
    create_connection!
    setting.start_learning!(at: 10.minutes.ago)

    LearnToneJob.perform_now
    assert_equal "running", setting.reload.learning_state   # 경계값은 아직 진행 중 표시 유지

    setting.start_learning!(at: 10.minutes.ago - 1.second)   # 10분을 넘었다 — 끊긴 것으로 보고 진행한다
    stub_learning_data
    stub_z_ai_success
    LearnToneJob.perform_now
    assert_equal "succeeded", setting.reload.learning_state
  end

  test "Z.ai 한도 초과는 30초 뒤 1회 재시도하고, 재시도까지 실패하면 ai_rate_limited로 마감한다" do
    # GEN-010 · GEN-012 · PRD 10.3
    create_connection!
    stub_learning_data
    stub_z_ai_error("1302", status: 429)

    LearnToneJob.perform_now   # 1차 시도 — 재시도 예약
    assert_equal "running", setting.reload.learning_state
    assert_equal 1, ActiveJob::Base.queue_adapter.enqueued_jobs.size

    retried = ActiveJob::Base.deserialize(ActiveJob::Base.queue_adapter.enqueued_jobs.last)
    assert_nothing_raised { retried.perform_now }   # 2차 시도 — 상한 도달
    assert_failed("ai_rate_limited")
  end

  test "Z.ai 일시 오류는 1회 재시도 후 ai_temporary로 마감한다" do
    # GEN-010 · PRD 10.3
    create_connection!
    stub_learning_data
    stub_z_ai_error("500", status: 500)

    LearnToneJob.perform_now
    assert_equal "running", setting.reload.learning_state

    retried = ActiveJob::Base.deserialize(ActiveJob::Base.queue_adapter.enqueued_jobs.last)
    retried.perform_now
    assert_failed("ai_temporary")
  end

  test "Instagram 일시 오류는 1회 재시도 후 instagram_temporary로 마감한다" do
    # GEN-010 · GEN-012 · PRD 10.3
    create_connection!
    WebMock.stub_request(:get, %r{\A#{Regexp.escape("https://graph.facebook.com/v27.0/#{ACCOUNT_ID}/media")}(\?.*)?\z}).to_timeout

    LearnToneJob.perform_now
    assert_equal "running", setting.reload.learning_state

    retried = ActiveJob::Base.deserialize(ActiveJob::Base.queue_adapter.enqueued_jobs.last)
    retried.perform_now
    assert_failed("instagram_temporary")
  end

  test "재시도 대상이 아닌 Z.ai 오류는 재시도 없이 바로 실패한다" do
    # GEN-012 — 재시도 금지 오류(인증·잔액·민감·잘못된 요청·응답 형식·키 미등록)
    create_connection!
    stub_learning_data

    {
      "1001" => "ai_authentication",
      "1113" => "ai_balance",
      "1301" => "ai_sensitive",
      "1214" => "ai_invalid_request"
    }.each do |code, expected|
      BotSetting.current.update!(learning_state: nil, tone_profile: nil)
      stub_z_ai_error(code)

      LearnToneJob.perform_now

      assert_failed(expected)
      assert_empty ActiveJob::Base.queue_adapter.enqueued_jobs, "#{code} 오류는 재시도하면 안 된다"
      WebMock.reset!
      stub_learning_data
    end

    # 응답 형식 오류 — content가 없는 정상 응답
    stub_z_ai(json: { "choices" => [ { "message" => { "content" => nil }, "finish_reason" => "length" } ] })
    LearnToneJob.perform_now
    assert_failed("ai_response")
    assert_empty ActiveJob::Base.queue_adapter.enqueued_jobs
  end

  test "API 키가 없으면 재시도 없이 ai_key_missing으로 실패한다" do
    # PRD 10.2 — ConfigurationError
    create_connection!
    stub_learning_data
    Rails.application.credentials.config[:z_ai] = { api_key: "" }
    Rails.application.credentials.instance_variable_set(:@options, nil)

    assert_nothing_raised { LearnToneJob.perform_now }

    assert_failed("ai_key_missing")
    assert_empty ActiveJob::Base.queue_adapter.enqueued_jobs
  end

  test "인스타그램 연결이 끊겼다고 판정되면 connection_broken으로 실패한다(ACC-005)" do
    # ACC-005 — 토큰 무효
    create_connection!
    stub_instagram(:get, "v27.0/#{ACCOUNT_ID}/media",
                   json: { "error" => { "message" => "토큰이 유효하지 않다", "code" => 190, "type" => "OAuthException" } },
                   status: 400)

    assert_nothing_raised { LearnToneJob.perform_now }

    assert_failed("connection_broken")
    assert_empty ActiveJob::Base.queue_adapter.enqueued_jobs
  end

  test "오류 클래스를 실패 코드로 바꾼다" do
    # 학습 실패 코드 대응표 — GEN-010·012, ACC-005, COL-004
    job = LearnToneJob.new
    {
      ZAi::ConfigurationError.new("m") => "ai_key_missing",
      ZAi::AuthenticationError.new("m", code: "1001") => "ai_authentication",
      ZAi::BalanceError.new("m", code: "1113") => "ai_balance",
      ZAi::SensitiveContentError.new("m", code: "1301") => "ai_sensitive",
      ZAi::InvalidRequestError.new("m", code: "1214") => "ai_invalid_request",
      ZAi::RateLimitError.new("m", code: "1302") => "ai_rate_limited",
      ZAi::TransientError.new("m") => "ai_temporary",
      ZAi::ResponseError.new("m") => "ai_response",
      Instagram::TransientError.new("m") => "instagram_temporary",
      Instagram::ApiError.new("m", code: 1) => "instagram_error",
      CommentCollections::Paused.new => "collection_paused",
      CommentCollections::ConnectionBroken.new => "connection_broken",
      ActiveRecord::RecordNotFound.new => "connection_broken",
      StandardError.new("m") => "error"
    }.each do |error, expected|
      # failure_code는 private — send로 검증한다
      assert_equal expected, job.send(:failure_code, error), "#{error.class.name}의 실패 코드가 다르다"
    end
  end

  test "요청·응답 본문과 API 키를 로그에 남기지 않는다(SEC-004)" do
    # SEC-004 — 비밀값·본문 비노출
    create_connection!
    stub_learning_data
    stub_z_ai_success

    original_logger = Rails.logger
    captured = StringIO.new
    Rails.logger = ActiveSupport::Logger.new(captured)
    begin
      LearnToneJob.perform_now
    ensure
      Rails.logger = original_logger
    end

    logged = captured.string
    refute_includes logged, ConnectionTestData::FAKE_TOKEN_1
    refute_includes logged, FAKE_ZAI_KEY
    refute_includes logged, SECRET_COMMENT_TEXT
    refute_includes logged, CollectionTestData::NEXT_URL_TOKEN_MARKER
  end
end
