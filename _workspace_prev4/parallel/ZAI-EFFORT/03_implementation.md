# 03_implementation — ZAI-EFFORT (reasoning_effort 파라미터 추가)

## 변경 요약
- `app/services/z_ai/client.rb`
  - `chat_json`에 `reasoning_effort: "low"` 키워드 인자 추가(기본 low), `build_body`에 전달해 요청 본문 최상위에 `"reasoning_effort"` 키로 실림(10.2). 기존 키 유지.
  - 클래스 주석에 한 줄 추가: `reasoning_effort 기본 low — 추론 깊이 조절(GLM-5.2+, PRD 10.2).`
- `test/services/z_ai/client_test.rb`
  - 신규 테스트 2건: 기본 low 실림(10.2), `reasoning_effort: "high"` override(10.2). 기존 `assert_requested_once_with` 방식 재사용.

## generate_profile_service_test 수정 여부
수정하지 않았다 — 요청 본문 전체를 exact-match 단언하는 테스트가 없어(본문 구조 변화에 영향받는 단언 없음) 본문에 키가 추가돼도 기존 테스트가 그대로 통과했다.

## 검증 결과
- `RAILS_ENV=test tmp/rt.sh bin/rails test test/services/z_ai/ test/services/tone_learnings/generate_profile_service_test.rb test/jobs/learn_tone_job_test.rb` → **58 runs, 255 assertions, 0 failures, 0 errors, 0 skips**
- `bin/rails zeitwerk:check` → 통과
- `bin/rubocop` → 112 files inspected, no offenses

## 적용 Rule ID
10.2 (Z.ai 파라미터), SEC-004 (기존 로그 비노출 테스트 유지 — 변경 없이 통과)

## 주의 사항
없음. 호출부(GenerateProfileService 등)는 변경 없이 기본 low를 받는다.
