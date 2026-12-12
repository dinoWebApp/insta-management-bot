# frozen_string_literal: true

require "test_helper"

# 백로그 재평가 통합 테스트 — 설정 저장(소거) → 생성 주기(재평가) 체인(F9 13.4·GEN-001·002 조건부 예외).
# Z.ai는 가짜 클라이언트(ZAi::Client.new 싱글턴 교체 — minitest/mock이 없는 프로젝트 관례)로 대체한다(PRD 12.6).
class BacklogRegenerationTest < ActionDispatch::IntegrationTest
  BODY_TEXTS = [ "소중한 후기 감사합니다 😊", "봐주셔서 감사해요 🙌" ].freeze

  def setup
    @now = Time.current.change(usec: 0) # 나노초 경합 회피 — 시계를 고정한다(프로젝트 관례)
    travel_to(@now)
    log_in_as
    @post = CollectionTestData.create_post!(caption: "오늘 세미나 후기입니다")
    reasons = ReplyGenerations::SKIP_REASONS
    @bot_off = CollectionTestData.create_comment!(post: @post, commented_at: @now - 2.hours)
    @expired = CollectionTestData.create_comment!(post: @post, commented_at: @now - 30.hours)
    @bot_off.update!(skip_reason: reasons[:bot_off_period], skip_at: @now)
    @expired.update!(skip_reason: reasons[:validity_expired], skip_at: @now)
    # 유효 시간 밖으로 확정 — created_at을 경계보다 과거로 고정(GEN-002)
    @expired.update_column(:created_at, @now - 25.hours)
    @setting = BotSetting.current
    @setting.update!(mode: "approval", generate_backlog_replies: false, enabled: true)
  end

  def teardown
    travel_back
  end

  # 응답 큐형 가짜 Z.ai 클라이언트 — generate_reply_service_test의 ScriptedZAiClient와 같은 관례.
  class ScriptedZAiClient
    def initialize(texts)
      @texts = texts
    end

    def chat_json(model:, system:, user:, max_tokens:, **_options)
      text = @texts.shift or raise ZAi::ResponseError, "스크립트에 응답이 없습니다"
      ZAi::Result.new(content: JSON.generate({ "reply" => text }), finish_reason: "stop",
                      usage: { "prompt_tokens" => 10, "completion_tokens" => 5 }, raw: nil)
    end
  end

  def with_fake_z_ai_client(client)
    original = ZAi::Client.method(:new)
    ZAi::Client.define_singleton_method(:new, ->(*) { client })
    yield
  ensure
    ZAi::Client.define_singleton_method(:new, original)
  end

  test "스위치를 끔에서 켬으로 저장하면 건너뜁 기록이 소거되고 다음 생성 주기가 재평가한다 (13.4·GEN-001·002)" do
    # 1. 소거 — 설정 저장(끔→켬)이 ClearBacklogSkips를 실행한다
    patch bot_settings_path, params: { bot_setting: { generate_backlog_replies: "1" } }
    assert_redirected_to bot_settings_path
    assert_nil @bot_off.reload.skip_reason # GEN-001 — '봇 꺼짐 기간' 소거
    assert_nil @bot_off.reload.skip_at
    assert_nil @expired.reload.skip_reason # GEN-002 — '유효 시간 경과' 소거
    assert_nil @expired.reload.skip_at

    # 2. 재평가 — 생성 주기(잡 경로)가 소거된 댓글을 답장 대상으로 만든다
    #    봇 꺼짐 수집(collected_with_bot_on: false)·유효 시간 밖(created_at 25시간 전)이지만
    #    백로그 스위치가 켜져 있어 GEN-001·002 판정을 우회한다
    assert @setting.reload.generate_backlog_replies?
    with_fake_z_ai_client(ScriptedZAiClient.new(BODY_TEXTS.dup)) do
      GenerateRepliesJob.perform_now
    end

    # 3. 단언 — 댓글별 pending 답글 1행(승인 모드 · 가짜 응답 텍스트)
    [ @bot_off, @expired ].each_with_index do |comment, i|
      reply = InstagramReply.find_by(instagram_comment_id: comment.id)
      assert_not_nil reply, "댓글 #{comment.id}의 답글 행이 생성되어야 한다"
      assert_equal "pending", reply.status
      assert_equal "approval", reply.mode
      assert_equal BODY_TEXTS[i], reply.text
    end
  end

  test "스위치를 끔 상태로 유지하면 생성 주기가 기간 밖 댓글을 다시 건너뜁 기록으로 남긴다 (GEN-001·002)" do
    patch bot_settings_path, params: { bot_setting: { generate_backlog_replies: "0" } }
    assert_redirected_to bot_settings_path
    assert_equal [ ReplyGenerations::SKIP_REASONS[:bot_off_period], ReplyGenerations::SKIP_REASONS[:validity_expired] ],
      [ @bot_off.reload.skip_reason, @expired.reload.skip_reason ]

    with_fake_z_ai_client(ScriptedZAiClient.new(BODY_TEXTS.dup)) do
      GenerateRepliesJob.perform_now
    end

    assert_empty InstagramReply.where(instagram_comment_id: [ @bot_off.id, @expired.id ])
    # GEN-001·002 — 소거 없이 기존 건너뜁 기록이 유지된다(한 댓글 1회 평가)
    assert_equal ReplyGenerations::SKIP_REASONS[:bot_off_period], @bot_off.reload.skip_reason
    assert_equal ReplyGenerations::SKIP_REASONS[:validity_expired], @expired.reload.skip_reason
  end
end
