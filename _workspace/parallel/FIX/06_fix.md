# Phase 6 — 리뷰 BLOCKER 수정 (교정 체인 순서)

## 수정 내용
- `app/services/reply_generations/generate_reply_service.rb`: `generate_for_comment` 체인에서 `apply_typo_corrections`를 `restore_mentions` 앞으로 이동 (교정 → 멘션 복원 → 음식 이모지). ASCII 교정(pasta→파스타)이 복원된 실제 멘션을 오염하는 결함 해소(SEC-005).
- `PRD.md` 10.2 ⑤: 3차 문장 "멘션 복원 직후·음식 이모지 규칙 전에" → "음식 이모지 규칙 전·멘션 복원 전(AI 응답 문구에만 적용)" 교체, 4차 체인 서술을 "오타 교정 → 멘션 복원(SEC-005) → 음식 이모지 → 가드"로 교체.
- `test/services/reply_generations/generate_reply_service_test.rb`: 회귀 테스트 1건 추가 — username `pasta_lover`, AI 응답 "pasta 맛집이네요 @아이디 다음에 또 갈게요❤️" → `@pasta_lover` 원문 유지 + "파스타 맛집이네요" 교정 단언.

## 검증
- `bin/rubocop`: 165 files inspected, no offenses (0 에러)
- `bin/rails test test/services/reply_generations/generate_reply_service_test.rb`: 65 runs, 237 assertions, 0 failures, 0 errors, 0 skips
