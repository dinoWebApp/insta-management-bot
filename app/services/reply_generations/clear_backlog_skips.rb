# 백로그 재평가를 위한 건너뜁 기록 소거(F9 13.4·GEN-001·002 조건부 예외).
# 봇 끔→켬 저장 시 '봇 꺼짐 기간'·'유효 시간 경과' 건너뜁 기록만 지워 다음 생성 주기에 재평가한다.
# 다른 사유(숨김·삭제·차단·이미 답한 등)는 유지한다 — 재평가 대상이 아니라는 운영 판단이 남는다.
module ReplyGenerations
  class ClearBacklogSkips
    def call
      InstagramComment.where(skip_reason: [
        SKIP_REASONS[:bot_off_period],
        SKIP_REASONS[:validity_expired]
      ]).update_all(skip_reason: nil, skip_at: nil)
    end
  end
end
