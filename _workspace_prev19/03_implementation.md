
## 2026-12-13 Standard Phase 3 — CI 실패 2건·대시보드 수치 불일치 수정

- `test/test_helper.rb`: 전역 더미 `z_ai.api_key` 세팅(CI 키 없는 환경에서 `ZAi::Client.new` 초기화 ConfigurationError 방지 — HTTP는 WebMock이 가로챔다)
- `test/support/collection_test_data.rb`: `create_post!`·`create_comment!` 식별자에 `SecureRandom.hex(4)` 접미사 — 테스트 케이스 간 시퀀스 리셋으로 인한 uniqueness 간헐 실패 제거(`require "securerandom"` 추가)
- `app/queries/dashboards/today_metrics_query.rb`: `pending_now`에 운영자 대댓글 있는 댓글 제외 — 승인 대기 함(`bot_pending_replies`)과 동일 기준(9.2·RPL-001)
- `test/queries/dashboards/today_metrics_query_test.rb`: 운영자 대댓글 제외 테스트 1건 추가
- `client_test.rb` 무변경 — 기존 테스트가 config 임시 변경·복원 구조라 전역 더미 키와 충돌 없음

검증: `bin/rubocop` 167 files no offenses · 스코프 테스트 94 runs, 320 assertions, 0 failures, 0 errors

## 추가 위임 (2026-12-13 운영 실측 2건 — 절약 모드 Standard Phase 3)

- `app/services/reply_generations/generate_reply_service.rb`
  - 시스템 프롬프트에 담백·간결 지시 추가: "짧고 담백하게 쓴다 — 1~2문장, 과장된 칭찬·아부 표현 금지"(문장 완전성 지시 뒤 한 줄)
  - `MAX_TOKENS` 3000 → 5000 상향(주석 갱신 — reasoning high의 사고 토큰이 3000도 초과해 ResponseError 실패한 운영 실측)
- `test/services/reply_generations/generate_reply_service_test.rb`
  - max_tokens 단언 3000 → 5000 갱신(테스트명·주석 포함)
  - "짧고 담백한 답글 지시" 단언 테스트 1건 추가(10.2)
- 검증: `bin/rubocop` 0 offense · 대상 테스트 68 runs, 247 assertions, 0 failures, 0 errors
- 적용 Rule: 10.2, GEN-007(길이·톤 품질 보조)
