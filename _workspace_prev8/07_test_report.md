# 07 테스트 보고 — 백로그 재평가 통합 테스트 (Phase 7)

- 날짜: 2026-12-12
- 대상 파일: `test/integration/backlog_regeneration_test.rb` (신규)
- 실행: `RAILS_ENV=test tmp/rt.sh bin/rails test test/integration/backlog_regeneration_test.rb`

## 결과

- 2 runs, 24 assertions, 0 failures, 0 errors, 0 skips
- RuboCop(대상 파일): no offenses

## 테스트 케이스

1. `스위치를 끔에서 켬으로 저장하면 건너뜁 기록이 소거되고 다음 생성 주기가 재평가한다 (13.4·GEN-001·002)`
   - PATCH `bot_settings_path`(generate_backlog_replies=1) → 소거 확인(skip_reason·skip_at nil)
   - 잡 경로(`GenerateRepliesJob.perform_now` + `ZAi::Client.new` 싱글턴 교체 가짜) →
     봇 꺼짐 수집·유효 시간 밖 댓글 각각 pending·approval·가짜 응답 텍스트의 `InstagramReply` 생성 확인
2. `스위치를 끔 상태로 유지하면 생성 주기가 기간 밖 댓글을 다시 건너뜁 기록으로 남긴다 (GEN-001·002)`
   - 소거 없음 → 생성 주기도 답글 행 0건, 기존 건너뜁 기록 유지

## 구현 버그

- 없음(테스트 코드 탓 실패 0건, 코드 탓 실패 0건)

## 비고

- 시간 경계는 `travel_to`로 시계 고정 + `usec: 0`(나노초 경합 회피, 기존 관례 준수)
- 외부 API 실호출 0건 — ScriptedZAiClient 가짜 응답만 사용(PRD 12.6)
