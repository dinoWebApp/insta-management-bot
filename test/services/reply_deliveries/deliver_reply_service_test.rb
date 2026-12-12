# frozen_string_literal: true

require "test_helper"

# 답글 1건 발송 서비스 — 외부 클라이언트는 주입 가짜로 대체한다(PRD 12.6).
class ReplyDeliveries::DeliverReplyServiceTest < ActiveSupport::TestCase
  setup do
    @connection = create_connection!
    @setting = BotSetting.current
    @post = CollectionTestData.create_post!
    @comment = CollectionTestData.create_comment!(post: @post)
    @reply = InstagramReply.create!(
      instagram_comment: @comment, text: "감사합니다!", mode: "auto",
      status: "posting", approved_at: 1.minute.ago
    )
  end

  test "pending 행은 발송 대상이 아니다 — 호출 없이 skipped" do
    # RPL-001 — 잡이 mark_posting!한 행만 발송한다
    @reply.update!(status: "pending")
    client = fake_client

    result = run_service(client: client)

    assert result.state == :skipped
    assert_equal [], client.calls
    assert_equal "pending", @reply.reload.status
  end

  test "연결이 끊겼으면 API 호출 없이 auth 실패로 마감한다" do
    # ACC-005 — 이중 방어 입구 가드
    @connection.update!(status: "error", last_error_code: "190")
    client = fake_client

    result = run_service(client: client)

    assert_not result.ok?
    assert_equal [], client.calls
    assert_equal "failed", @reply.reload.status
    assert_equal "auth", @reply.failure_kind
  end

  test "대상 댓글이 숨겨져 있으면 발송하지 않고 실패로 마감한다" do
    # RPL-004 — hidden true → 발송 없음
    client = fake_client(comment_data: { "id" => @comment.instagram_comment_id, "hidden" => true })

    result = run_service(client: client)

    assert_not result.ok?
    assert_equal [ :comment ], client.calls
    assert_equal "failed", @reply.reload.status
    assert_equal "target_gone", @reply.failure_kind
  end

  test "계정주인이 이미 답변했으면 발송하지 않는다" do
    # RPL-004 — replies.from.username이 연결 username과 일치(대소문자·@ 무시)
    client = fake_client(comment_data: {
      "id" => @comment.instagram_comment_id, "hidden" => false,
      "replies" => [ { "id" => "r9", "from" => { "id" => "999", "username" => "@Tester" } } ]
    })

    result = run_service(client: client)

    assert_not result.ok?
    assert_equal [ :comment ], client.calls
    assert_equal "target_gone", @reply.reload.failure_kind
  end

  test "계정주인 판정은 계정 id 일치로도 한다" do
    # RPL-004 — from.id == 연결 계정 id
    client = fake_client(comment_data: {
      "id" => @comment.instagram_comment_id,
      "replies" => [ { "id" => "r9", "from" => { "id" => ConnectionTestData::ACCOUNT_ID, "username" => "other" } } ]
    })

    result = run_service(client: client)

    assert_equal "target_gone", @reply.reload.failure_kind
  end

  test "직전 확인이 일시 오류면 posting을 유지하고 temporary를 돌려준다" do
    # RPL-004·RPL-009 — 잡이 재시도한다
    client = fake_client(comment_error: Instagram::TransientError.new("일시 오류", code: 1))

    result = run_service(client: client)

    assert result.temporary?
    assert_equal "posting", @reply.reload.status
    assert_nil @reply.failure_kind
  end

  test "직전 확인에서 토큰 무효면 실패로 마감한다" do
    # RPL-004 예외 — 일시 오류가 아닌 분류는 재시도 없이 마감
    client = fake_client(comment_error: Instagram::InvalidTokenError.new("토큰 만료", code: 190))

    result = run_service(client: client)

    assert_not result.ok?
    assert_equal "failed", @reply.reload.status
    assert_equal "auth", @reply.failure_kind
  end

  test "발송 성공 — posted 기록과 봇 답글 행 저장" do
    # RPL-007 — 성공 응답 id 확인 후 posted + instagram_reply_id + posted_at
    # LRN-002(2단계 계약) — 봇 답글 행: author_kind bot, parent 연결
    client = fake_client(create_reply_id: "ig-reply-77")

    result = run_service(client: client)

    assert result.ok?
    assert_equal "posted", @reply.reload.status
    assert_equal "ig-reply-77", @reply.instagram_reply_id
    assert @reply.posted_at.present?

    bot_comment = InstagramComment.find_by!(instagram_comment_id: "ig-reply-77")
    assert_equal "bot", bot_comment.author_kind
    assert_equal @comment.id, bot_comment.parent_id
    assert_equal true, bot_comment.collected_with_bot_on
  end

  test "봇 답글 행이 이미 있으면 중복 저장하지 않는다" do
    # COL-002와 같은 패턴 — 같은 인스타 답글 2회 처리 → 1건
    CollectionTestData.create_comment!(
      post: @post, instagram_comment_id: "ig-reply-77",
      username: "tester", author_kind: "bot"
    )
    client = fake_client(create_reply_id: "ig-reply-77")

    assert run_service(client: client).ok?
    assert_equal 1, InstagramComment.where(instagram_comment_id: "ig-reply-77").count
  end

  test "등록이 일시 오류면 posting을 유지한다" do
    # RPL-009 — 재시도 대상
    client = fake_client(create_reply_error: Instagram::TransientError.new("일시 오류", code: 2))

    result = run_service(client: client)

    assert result.temporary?
    assert_equal "posting", @reply.reload.status
  end

  test "계정 제한 오류 — 재시도 없이 실패 마감과 봇 자동 정지" do
    # RPL-010 — 발송 도메인 전용 결선
    @setting.update!(enabled: true)
    client = fake_client(create_reply_error: Instagram::AccountRestrictedError.new("계정 제한", code: 368))

    result = run_service(client: client)

    assert_not result.ok?
    assert_equal "failed", @reply.reload.status
    assert_equal "account_restricted", @reply.failure_kind
    assert_not BotSetting.current.enabled? # RPL-010 — 봇 자동 정지
  end

  test "토큰 무효 — 실패 마감과 연결 끊김 기록" do
    # ACC-005 — mark_broken! 경유
    client = fake_client(create_reply_error: Instagram::InvalidTokenError.new("토큰 만료", code: 190))

    result = run_service(client: client)

    assert_not result.ok?
    assert_equal "auth", @reply.reload.failure_kind
    assert_equal "error", @connection.reload.status
  end

  test "미분류 오류 — unknown으로 실패 마감" do
    # 10.1.1 분류표 외
    client = fake_client(create_reply_error: Instagram::ApiError.new("기타 오류", code: 999))

    result = run_service(client: client)

    assert_not result.ok?
    assert_equal "unknown", @reply.reload.failure_kind
  end

  test "URL 포함 문구는 발송 직전 가드로 hold 마감하고 create_reply를 호출하지 않는다" do
    # B1·GEN-006 — 생성 가드 재시도 창이나 무검증 수정으로 들어온 위반 문구도 발송 직전에 막는다
    @reply.update!(text: "자세히는 https://example.com 에서")
    client = fake_client

    result = run_service(client: client)

    assert_equal :skipped, result.state
    assert_equal [ :comment ], client.calls # POST 없음
    assert_equal "hold", @reply.reload.status
    assert_includes @reply.hold_reason, "발송 직전 재검사"
  end

  test "최대 길이 초과 문구도 발송 직전 가드로 hold 마감한다" do
    # B1·RPL-002 — reply_max_length(500) 초과
    @reply.update!(text: "가" * 501)
    client = fake_client

    result = run_service(client: client)

    assert_equal :skipped, result.state
    assert_equal [ :comment ], client.calls
    assert_equal "hold", @reply.reload.status
    assert_includes @reply.hold_reason, "발송 직전 재검사"
  end

  test "revise가 URL 포함 문구로 수정하면 거부하고 text를 바꾸지 않는다" do
    # B1·GEN-006 — 무검증 수정 경로 차단
    @reply.update!(status: "pending")

    result = ReplyDeliveries::ReviseReplyService.new(
      reply: @reply, text: "링크는 http://x.com 에서", setting: @setting
    ).call

    assert_equal :error, result.state
    assert_equal "감사합니다!", @reply.reload.text
  end

  test "revise가 최대 길이를 넘는 문구로 수정하면 거부한다" do
    # B1·RPL-002
    @reply.update!(status: "pending")

    result = ReplyDeliveries::ReviseReplyService.new(
      reply: @reply, text: "가" * 501, setting: @setting
    ).call

    assert_equal :error, result.state
    assert_equal "감사합니다!", @reply.reload.text
  end

  test "직전 확인에서 토큰 무효면 mark_broken!과 stopped를 돌려준다" do
    # R-3·ACC-005 — target 검사 중 auth도 handle_failure의 auth 결선과 같이 마감한다
    client = fake_client(comment_error: Instagram::InvalidTokenError.new("토큰 만료", code: 190))

    result = run_service(client: client)

    assert_equal :stopped, result.state
    assert_equal "failed", @reply.reload.status
    assert_equal "auth", @reply.failure_kind
    assert_equal "error", @connection.reload.status
  end

  test "첫 시도 — 점유 시각 이후 계정주인 답변만 있으면 봇 게시로 오인하지 않는다" do
    # R-5 — 시각 기반 감지는 재시도에만 적용한다. 첫 시도의 계정주인 답변은 target_gone으로 마감
    timestamp = Time.current.iso8601
    client = fake_client(comment_data: {
      "id" => "c", "hidden" => false,
      "replies" => [ { "id" => "r-manual", "from" => {
        "id" => ConnectionTestData::ACCOUNT_ID, "username" => "tester"
      }, "timestamp" => timestamp } ]
    })

    result = run_service(client: client)

    assert_equal :failed, result.state
    assert_equal "failed", @reply.reload.status
    assert_equal "target_gone", @reply.failure_kind
    assert_nil @reply.instagram_reply_id # 봇 게시 오인 기록 없음
    assert_equal [ :comment ], client.calls
  end

  test "재시도 — 점유 시각 이후 계정주인 명의 답변을 봇 게시로 마감한다" do
    # RPL-008·R-5 — retry_attempt에서만 시각 기반 감지가 켜진다(LRN-002 봇 행 기록 포함)
    timestamp = Time.current.iso8601
    client = fake_client(comment_data: {
      "id" => "c", "hidden" => false,
      "replies" => [ { "id" => "r-unknown", "from" => {
        "id" => ConnectionTestData::ACCOUNT_ID, "username" => "tester"
      }, "timestamp" => timestamp } ]
    })
    service = ReplyDeliveries::DeliverReplyService.new(
      reply: @reply, connection: @connection, setting: @setting, client: client, retry_attempt: true
    )

    result = service.call

    assert result.ok?
    assert_equal "posted", @reply.reload.status
    assert_equal "r-unknown", @reply.instagram_reply_id
    bot_comment = InstagramComment.find_by!(instagram_comment_id: "r-unknown")
    assert_equal "bot", bot_comment.author_kind
    assert_equal @comment.id, bot_comment.parent_id
  end

  private

  def fake_client(comment_data: { "id" => "c", "hidden" => false, "replies" => [] },
                  create_reply_id: "ig-reply-1", comment_error: nil, create_reply_error: nil)
    FakeDeliverClient.new(comment_data: comment_data, create_reply_id: create_reply_id,
                          comment_error: comment_error, create_reply_error: create_reply_error)
  end

  def run_service(client:)
    ReplyDeliveries::DeliverReplyService.new(
      reply: @reply, connection: @connection, setting: @setting, client: client
    ).call
  end

  # 외부 호출 없이 쓰는 가짜 Instagram 클라이언트(PRD 12.6).
  class FakeDeliverClient
    attr_reader :calls

    def initialize(comment_data:, create_reply_id:, comment_error:, create_reply_error:)
      @comment_data = comment_data
      @create_reply_id = create_reply_id
      @comment_error = comment_error
      @create_reply_error = create_reply_error
      @calls = []
    end

    def comment(comment_id:, **_options)
      @calls << :comment
      raise @comment_error if @comment_error

      @comment_data
    end

    def create_reply(comment_id:, message:)
      @calls << :create_reply
      raise @create_reply_error if @create_reply_error

      @create_reply_id
    end
  end
end
