# frozen_string_literal: true

module ReplyGenerations
  # 운영자 '다시 생성' — F5. 승인 대기·보류·실패·거절됨·삭제됨 답글 1건을 대상 댓글로 다시 생성해
  # 새 답글 행을 만든다. 이전 행은 그 상태로 남는다(이력 — RPL-011).
  # deleted 포함 — PRD 8.4 "거절됨·삭제됨 건은 다시 생성으로 새 답글을 만들 수 있다"(9.3 댓글함 버튼 노출).
  class RegenerateReplyService
    REGENERABLE_STATUSES = %w[pending hold failed rejected deleted].freeze

    # 클라이언트는 기본 인자에서 만들지 않는다 — 초기화 시점 평가라 재생성 불가 상태 검사보다 먼저
    # Z.ai 키를 요구하게 된다(CI 키 미설정 환경에서 ConfigurationError — 불가한 작업에 키를 요구하지 않는다).
    def initialize(setting: BotSetting.current, client: nil, now: Time.current)
      @setting = setting
      @client = client
      @now = now
    end

    def call(reply:)
      return failure("다시 생성할 수 없는 상태입니다") unless REGENERABLE_STATUSES.include?(reply.status)
      return failure("이미 답글이 준비되어 있습니다") if active_reply_conflicts?(reply) # GEN-011

      service = GenerateReplyService.new(setting: @setting, client: @client || ZAi::Client.new, now: @now)
      begin
        outcome = service.generate_for_comment(reply.instagram_comment)
      rescue ActiveRecord::RecordNotUnique
        # GEN-011 — 동시 재생성 경합은 유니크 인덱스가 막는다. 새 행 없이 실패로 돌려준다.
        return failure("이미 답글이 준비되어 있습니다")
      end
      new_reply = latest_reply_for(reply.instagram_comment)

      if outcome == :failed
        failure("답글 생성에 실패했습니다", reply: new_reply)
      elsif outcome.is_a?(String) # 건너뜁 사유(차단 등) — 새 행 없음
        failure("다시 생성 조건을 벗어났습니다(#{outcome})", reply: new_reply)
      else
        ReplyGenerations::RegenerationResult.new(success: true, reply: new_reply, reason: nil)
      end
    end

    private

    # 대상이 pending(승인 대기)이면 활성 답글이므로, 새 행 생성 전에 이전 행을 보류로 마감해
    # GEN-011 부분 유니크 인덱스를 비켜간다(직전 문구는 이전 행에 이력으로 남는다).
    def active_reply_conflicts?(reply)
      if reply.status == "pending"
        reply.mark_hold!(reason: "다시 생성으로 대체", at: @now)
        return false
      end

      InstagramReply.active.exists?(instagram_comment_id: reply.instagram_comment_id)
    end

    def latest_reply_for(comment)
      InstagramReply.where(instagram_comment_id: comment.id).order(:id).last
    end

    def failure(reason, reply: nil)
      ReplyGenerations::RegenerationResult.new(success: false, reply: reply, reason: reason)
    end
  end
end
