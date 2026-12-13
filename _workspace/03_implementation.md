
## Batch G — 답글 생성 품질 강화(2026-12-13, 절약 모드 Standard Phase 3)

- `app/services/reply_generations/generate_reply_service.rb`
  - TYPO_CORRECTIONS에 `"pasta" => "파스타"` 추가(운영 실측 영어 표기)
  - apply_typo_corrections 대소문자 무시(gsub 정규식 + Regexp.escape + /i)
  - REASONING_EFFORT = "high" 상수 추가·chat_json 호출에 전달(10.2 — 학습은 low 유지)
  - 시스템 프롬프트에 한글 표기·되풀이 감사 금지·문법 점검 지시 3문장 추가(⑤ 4차)
- `test/services/reply_generations/generate_reply_service_test.rb`
  - ScriptedZAiClient가 reasoning_effort 기록하도록 확장
  - 테스트 4건 추가: pasta 교정·대소문자 무시(Pasta·PASTA)·reasoning_effort high 전달·프롬프트 지시 3문장
- 검증: RuboCop 0 위반(165 files) / 테스트 64 runs 231 assertions 0 failures
- Rule ID: GEN-008 보조·10.2(파라미터·⑤ 후처리·프롬프트 지시)
