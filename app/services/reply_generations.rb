# 답글 생성 도메인 네임스페이스 — F5(PRD 7장 F5·10.2 답글 생성).
# 디렉터리 reply_generations/와 같은 이름의 명시적 네임스페이스 파일이다(Zeitwerk) —
# 결과 구조·건너뜁 사유 같은 상수를 모두 여기에 두어 어떤 클래스를 먼저 참조해도 함께 정의되게 한다.
module ReplyGenerations
  # 건너뜁(사유) 기록 라벨 — 8.5 표시 상태의 근거 값이다(GEN-001·002·003, PRD F5 기능명세).
  # 4단계 화면·테스트가 이 상수를 근거로 삼는다 — 값은 화면 라벨 문자열 그대로다.
  SKIP_REASONS = {
    owner_comment: "운영자 댓글",
    visitor_reply: "방문자 대댓글",
    bot_off_period: "봇 꺼짐 기간",
    hidden_or_deleted: "숨김·삭제 댓글",
    validity_expired: "유효 시간 경과",
    blocked_user: "차단 사용자",
    blocked_keyword: "차단 키워드",
    already_answered: "이미 답한 댓글"
  }.freeze

  # 1회 실행 결과 — 화면 표시·잡 로그용 건수(댓글 기준). skip_counts는 사유 라벨별 건수다.
  Result = Struct.new(:generated, :held, :skipped, :failed, :skip_counts, keyword_init: true) do
    def total
      generated + held + skipped + failed
    end
  end

  # 운영자 '다시 생성' 결과(F5 — 승인 대기·보류·실패·거절됨 건 대상).
  RegenerationResult = Struct.new(:success, :reply, :reason, keyword_init: true)
end
