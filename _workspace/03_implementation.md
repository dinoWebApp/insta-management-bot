# 03_implementation — 오타 교정 사전(PRD 10.2 ⑤ 3차)

## 변경 요약
- `app/services/reply_generations/generate_reply_service.rb`
  - `TYPO_CORRECTIONS` 상수 추가("니더"→"네요", "매의"→"맛의", freeze)
  - private `apply_typo_corrections(text)` 추가(gsub — 결정적·멱등)
  - 보정 체인에 1줄 삽입: restore_mentions(SEC-005) → 오타 교정(3차) → 음식 이모지 규칙(2차) → 가드(GEN-006~008). 기존 로직 무변경
- `test/services/reply_generations/generate_reply_service_test.rb` — 단위 테스트 4건 추가(니더 교정·매의 교정·오타 없음 무변경·체인 정합 "맛있니더 파스타❤️"→"맛있네요 파스타🍝")

## 검증 결과
- bin/rubocop: 2 files inspected, no offenses
- bin/rails test test/services/reply_generations/generate_reply_service_test.rb: 60 runs, 221 assertions, 0 failures, 0 errors, 0 skips (기존 56 + 신규 4)

## 적용 Rule ID
PRD 10.2 ⑤ 3차 · SEC-005(체인 순서 유지) · GEN-006~008(교정된 최종 문구가 가드 대상)
