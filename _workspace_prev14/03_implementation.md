# 03_implementation.md — 음식 이모지 규칙(PRD 10.2 ⑤ 2차)

## 변경 파일(2개)
- `app/services/reply_generations/generate_reply_service.rb`
  - 상수 `FOOD_EMOJI_RULES` 추가(음식 키워드→이모지, 우선순위 순, 첫 매칭 1개만)
  - private `apply_food_emoji_rule(text)` 추가 — 이모지 이미 있으면 무변경, 끝 이모지(변형선택자 FE0F 포함) 교체, 없으면 공백+이모지 추가
  - `generate_for_comment`의 restore_mentions 다음 줄에 호출 1줄 추가(restore 후·가드 전 — 이모지 추가로 인한 길이 초과도 기존 GEN-007 가드 흐름이 처리)
- `test/services/reply_generations/generate_reply_service_test.rb` — 단위 테스트 5건 추가
  1. 음식 단어(파스타)·이모지 없음 → " 🍝" 추가
  2. 이미 🍝 포함 → 무변경
  3. 마지막 일반 이모지(❤️ — U+2764+FE0F) → 🥩 교체
  4. 음식 단어 없음 → 무변경
  5. 이모지 추가로 길이 초과 → GEN-007 가드 흐름으로 보류(재생성분도 이모지 적용 후 초과로 hold)

## 검증 결과
- `bin/rubocop` (대상 2파일): 0 offense
- `bin/rails test test/services/reply_generations/generate_reply_service_test.rb`: 54 runs, 213 assertions, 0 failures, 0 errors
