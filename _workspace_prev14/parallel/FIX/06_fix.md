# 06_fix — 리뷰 WARNING 2건·테스트 보강 1건 최소 수정

## 수정 요약

- `app/services/reply_generations/generate_reply_service.rb`
  - FOOD_EMOJI_RULES 🥩 규칙에서 "촌" 키워드 제거(음식 단어 아님 — 부정 맥락 오검출 방지). 최종: `%w[우삼겹 삼겹 갈비 스테이크 고기 불고기 미트볼]`
  - `apply_food_emoji_rule` 마지막 이모지 교체 regex를 ZWJ 시퀀스 전체 교체로 확장 — `/(?:\p{Extended_Pictographic}(?:\uFE0F)?)(?:\u200D\p{Extended_Pictographic}(?:\uFE0F)?)*\z/u` (match?·sub 공용) — 👩‍🍳 같은 복합 이모지의 마지막 구성요소만 교체돼 불완전 시퀀스가 남던 문제 해소
- `test/services/reply_generations/generate_reply_service_test.rb`
  - ZWJ 케이스 추가: "고기 요리하느라 고생하셨어요👩‍🍳" → 👩‍🍳 전체가 🥩로 교체, "👩" 잔존 없음 단언
  - "촌" 제거 회귀 추가: "촌스러운" 포함·음식 키워드 없는 문구는 🥩 미적용(무변경)

## 검증 결과

- `bin/rubocop`: 165 files, no offenses (0 에러)
- `bin/rails test test/services/reply_generations/generate_reply_service_test.rb`: **56 runs, 217 assertions, 0 failures, 0 errors**

## 제약 준수

- 수정 파일 2개만(위 명시), Ruby 2칸, RuboCop -A 미사용, 외부 API 실호출 없음
