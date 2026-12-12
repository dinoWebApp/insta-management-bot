# frozen_string_literal: true

module ReplyGenerations
  # 아직 평가가 안 된 댓글(평가 대상)을 넓게 반환한다(PRD F5 구현 방식 — 8.5 표시 상태를 위해
  # 제외 사유도 건너뜁 기록으로 남겨야 하므로 쿼리에서 좁히지 않는다).
  # 유일한 필터: 건너뜁 기록 없음(skip_reason nil — 한 댓글 1회 평가)과 활성 답글 없음(GEN-011).
  # 판정(운영자 댓글·방문자 대댓글·봇 꺼짐·숨김·삭제·유효 시간·차단·이미 답한 댓글)은 서비스가
  # 순서대로 하고 `record_generation_skip!`로 기록한다.
  class PendingTargetsQuery
    def initialize(setting: BotSetting.current)
      @setting = setting
    end

    def call
      InstagramComment.where(skip_reason: nil)
                      .where.not(author_kind: "bot") # M3 — 봇 답글 행은 평가 대상이 아니다(LRN-002)
                      .where.not(id: comment_ids_with_active_reply) # GEN-011
                      .newest_first
    end

    private

    def comment_ids_with_active_reply
      InstagramComment.where(id: InstagramReply.active.select(:instagram_comment_id)).select(:id)
    end
  end
end
