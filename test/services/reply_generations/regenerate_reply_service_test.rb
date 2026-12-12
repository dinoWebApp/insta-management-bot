# frozen_string_literal: true

require "test_helper"

module ReplyGenerations
  # 운영자 '다시 생성' 서비스 테스트 — F5(RPL-011·GEN-011).
  class RegenerateReplyServiceTest < ActiveSupport::TestCase
    # GenerateReplyServiceTest의 ScriptedZAiClient를 재사용한다(같은 테스트 스코프에 정의돼 있다).
    CLIENT = GenerateReplyServiceTest::ScriptedZAiClient

    def setup
      @post = CollectionTestData.create_post!
      @setting = BotSetting.current
      @now = Time.current
    end

    def client
      @client ||= CLIENT.new
    end

    def service
      ReplyGenerations::RegenerateReplyService.new(setting: @setting, client: client, now: @now)
    end

    def reply_json(text)
      JSON.generate({ "reply" => text })
    end

    def fresh_comment
      CollectionTestData.create_comment!(post: @post, commented_at: @now - 1.minute, collected_with_bot_on: true)
    end

    def existing_reply(comment, status:, text: "이전 답글")
      InstagramReply.create!(instagram_comment: comment, text: text, mode: @setting.mode, status: status)
    end

    test "보류(hold) 답글을 다시 생성하면 새 pending 행을 만들고 이전 행은 hold로 남는다(RPL-011)" do
      # RPL-011 — 거절·재생성은 이력으로. 이전 행 상태 유지
      comment = fresh_comment
      old = existing_reply(comment, status: "hold")
      old.update!(hold_reason: "보류 사유", updated_at: @now)
      client.enqueue_content(reply_json("다시 만든 답글"))

      result = service.call(reply: old)

      assert_equal true, result.success
      new_reply = result.reply.reload
      assert_not_equal old.id, new_reply.id
      assert_equal "pending", new_reply.status
      assert_equal "다시 만든 답글", new_reply.text
      assert_equal "hold", old.reload.status # 이전 행 상태 유지
      assert_equal "보류 사유", old.hold_reason
    end

    test "실패(failed)·거절(rejected) 답글도 다시 생성할 수 있다" do
      # RPL-011 — 실패·거절도 이력으로 남기고 재생성은 새 행
      %w[failed rejected].each do |status|
        comment = fresh_comment
        old = existing_reply(comment, status: status)
        client.enqueue_content(reply_json("새 답글(#{status})"))

        result = service.call(reply: old)

        assert_equal true, result.success
        assert_equal "pending", result.reply.reload.status
        assert_equal status, old.reload.status
      end
    end

    test "삭제됨(deleted) 답글을 다시 생성하면 새 pending 행을 만들고 이전 행은 deleted로 남는다(RPL-011·PRD 8.4)" do
      # N4 회귀 — deleted는 비활성이라 부분 유니크 인덱스에 걸리지 않는다(댓글함 9.3 '다시 생성' 버튼 노출 상태)
      comment = fresh_comment
      old = existing_reply(comment, status: "deleted")
      client.enqueue_content(reply_json("다시 만든 답글"))

      result = service.call(reply: old)

      assert_equal true, result.success
      new_reply = result.reply.reload
      assert_not_equal old.id, new_reply.id
      assert_equal "pending", new_reply.status
      assert_equal "다시 만든 답글", new_reply.text
      assert_equal "deleted", old.reload.status # 이전 행 상태 유지
    end

    test "승인 대기(pending) 답글을 다시 생성하면 이전 행을 보류로 마감하고 새 행을 만든다(GEN-011)" do
      # GEN-011 — 활성 답글 유일. pending은 활성이라 새 행 생성 전 마감이 필요하다(브리핑 명시 예외)
      comment = fresh_comment
      old = existing_reply(comment, status: "pending")
      client.enqueue_content(reply_json("교체 답글"))

      result = service.call(reply: old)

      assert_equal true, result.success
      assert_equal "hold", old.reload.status
      assert_equal "다시 생성으로 대체", old.hold_reason
      assert_equal "pending", result.reply.reload.status
    end

    test "활성 답글이 이미 있으면 실패를 반환하고 새 행을 만들지 않는다(GEN-011)" do
      # GEN-011 — posting·posted 등 활성 충돌
      comment = fresh_comment
      old = existing_reply(comment, status: "hold")
      existing_reply(comment, status: "posting", text: "발송 중인 답글")
      count_before = InstagramReply.count

      result = service.call(reply: old)

      assert_equal false, result.success
      assert_includes result.reason, "이미 답글이 준비되어 있습니다"
      assert_equal count_before, InstagramReply.count
    end

    test "발송 완료(posted) 답글은 다시 생성할 수 없다" do
      # F5 — 재생성 대상은 승인 대기·보류·실패·거절됨뿐
      comment = fresh_comment
      old = existing_reply(comment, status: "posted")
      count_before = InstagramReply.count

      result = service.call(reply: old)

      assert_equal false, result.success
      assert_equal count_before, InstagramReply.count
    end

    test "키 미설정 환경에서도 서비스 생성은 예외를 내지 않고 불가 상태를 거부한다(CI-FIX·GEN-011)" do
      # CI(키 미설정) 회귀 — 기본 인자에서 ZAi::Client.new를 만들면 posted 거부 검사 전에
      # ConfigurationError가 났다. 생성 시점엔 예외가 없어야 하고, call은 키 없이 거부 사유를 반환한다.
      # WebMock 전역 차단(disable_net_connect!) 하이라 외부 호출이 나가면 NetConnectNotAllowed로 실패한다.
      comment = fresh_comment
      old = existing_reply(comment, status: "posted")

      plain_service = ReplyGenerations::RegenerateReplyService.new(setting: BotSetting.current)

      result = plain_service.call(reply: old)

      assert_equal false, result.success
      assert_includes result.reason, "다시 생성할 수 없는 상태입니다"
    end

    test "재생성 판정에서 건너뜁 사유가 나오면 실패를 반환한다" do
      # F5 — 재생성 조건을 벗어난 경우(예: 운영자가 이미 직접 대댓글을 단 뒤)
      comment = fresh_comment
      old = existing_reply(comment, status: "hold")
      CollectionTestData.create_owner_reply!(parent: comment)
      count_before = InstagramReply.count

      result = service.call(reply: old)

      assert_equal false, result.success
      assert_includes result.reason, "다시 생성 조건을 벗어났습니다"
      assert_equal count_before, InstagramReply.count
    end

    test "재생성 AI 실패 시 실패를 반환하고 실패 행을 남긴다(GEN-010·012)" do
      # GEN-010 — 재시도 1회 후 실패. RegenerationResult로 보고된다
      comment = fresh_comment
      old = existing_reply(comment, status: "hold")
      client.enqueue_error(ZAi::TransientError.new(nil, code: "1230"))
      client.enqueue_error(ZAi::TransientError.new(nil, code: "1230"))

      result = service.call(reply: old)

      assert_equal false, result.success
      assert_includes result.reason, "답글 생성에 실패했습니다"
      assert_equal "failed", result.reply.reload.status
      assert_equal "hold", old.reload.status
    end

    test "동시 재생성 경합(RecordNotUnique)은 예외를 노출하지 않고 실패를 반환한다" do
      # M4·GEN-011 — 두 실행이 경합해 유니크 인덱스가 걸려도 서비스는 실패 결과로 정리한다
      comment = fresh_comment
      old = existing_reply(comment, status: "hold")
      scripted = CLIENT.new
      scripted.enqueue_content(reply_json("경합 답글"))
      racer = ConcurrentZAiClient.new(comment: comment, inner: scripted)
      service = ReplyGenerations::RegenerateReplyService.new(setting: @setting, client: racer, now: @now)

      result = nil
      assert_nothing_raised { result = service.call(reply: old) }

      assert_equal false, result.success
      assert_includes result.reason, "이미 답글이 준비되어 있습니다"
      assert_equal "pending", racer.raced_row.reload.status # 경합에서 이긴 다른 실행의 행
    end

    # chat_json 시점에 다른 실행이 pending 행을 만들어 유니크 인덱스 충돌을 흉내 내는 가짜
    class ConcurrentZAiClient
      attr_reader :raced_row

      def initialize(comment:, inner:)
        @raced_comment = comment
        @inner = inner
        @raced_row = nil
      end

      def chat_json(model:, system:, user:, max_tokens:, **options)
        @raced_row = InstagramReply.create!(
          instagram_comment: @raced_comment, text: "동시 생성 행", mode: "auto", status: "pending"
        )
        @inner.chat_json(model: model, system: system, user: user, max_tokens: max_tokens, **options)
      end
    end
  end
end
