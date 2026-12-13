
## Phase 3 — '이미 시도한 문구' 프롬프트 섹션(10.2 다양성 지시 ④) — Standard 절약, 2026-12-13

- `app/services/reply_generations/generate_reply_service.rb`
  - `PREVIOUS_ATTEMPTS_LIMIT = 8` 상수 추가
  - private `previous_attempt_texts(comment)`: 전 행 text + text_history 역순, "(생성 실패)"·blank 제외, strip 중복 제거, 최신순 최대 8건
  - `Prompt.new`에 `previous_attempt_texts:` 전달, `previous_attempts_section`(recent_posted_section 다음·guide_section 앞, 빈 배열 생략, `masked()` 경유 — SEC-005)
- `test/services/reply_generations/generate_reply_service_test.rb`: 테스트 5건 추가(섹션 포함·history 포함/실패 자리표시 제외·멘션 마스킹 SEC-005·첫 생성 생략·상한 8건+중복 1회)
- 검증: rubocop 대상 2파일 0 위반 / 테스트 48 runs 202 assertions 0 실패 (외부 API 실호출 없음 — ScriptedZAiClient)
