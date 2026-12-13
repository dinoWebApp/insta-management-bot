# Phase 5 — 리뷰 기록 (Reviewer-lite)

- 판정: **APPROVED** — BLOCKER 0 · CRITICAL 0 · WARNING 0
- Rule ID: pending_now가 bot_pending_replies와 **SQL 동치**(동일 joins+NULL 가드 NOT IN — 카드↔함 수치 정합, 9.2·RPL-001·DSH-002)·프롬프트 신규 문장은 GEN-005·SEC-005·GEN-006 지시와 충돌 없음(Regenerate 재위임 호출에도 동일 적용)·PRD 9.2·10.2 갱신 일치
- 엣지: 전역 더미 키 `||=`(실제 키 보존·명백한 테스트 전용 플레이스홀더 — SEC-004 위반 없음)·"키 없음"을 요구하는 테스트(client_test 197·warnings_query 91·learn_tone_job 232)는 `api_key: ""` 명시+ensure 복원 구조라 무충돌(해당 파일 실행 통과)·NOT IN NULL 함정 가드 유지·MAX_TOKENS 5000은 PROFILE_MAX_TOKENS=4000과 상수 분리(혼동 없음)·SecureRandom 접미사는 식별자 단언 테스트 0건·시드와 무관
- 영향: 대상 3파일 101 runs·자격관련 6파일 137 runs — 전부 0 failures·Brakeman 0
- 비고(재발 방지 기록): regenerate_reply_service_test.rb:9가 형제 테스트 클래스 상수(GenerateReplyServiceTest::ScriptedZAiClient)를 정의 시점 참조 — 단독 로드 시 NameError(기존 구조·본 diff 미관여·전체 실행 정상). 단독 실행 빈도가 높아지면 CLIENT 상수를 파일 내 정의로 옮기는 후속 정리 권장
