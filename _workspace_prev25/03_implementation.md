# 구현 기록 — 답방 정렬 오름차순(Fast)(2026-12-28)

## 변경

- `app/queries/reciprocal_visits/accounts_query.rb` — 정렬을 partition 방식으로: 대기 rows `last_commented_at` **오름차순**(오래된 댓글부터 — 가장 밀린 계정부터), 완료 rows 내림차순 유지, "대기 먼저" 유지. 주석에 9.6·사용자 요청 명시.
- 테스트 — 정렬 단언 갱신(old_pending가 첫 행)
- PRD 9.6 — 정렬 문구 갱신(오케스트레이터)

## 게이트

- 스코프: 27 runs / 89 assertions / 0 failures
- 전체: **745 runs / 3,199 assertions / 0 failures** · RuboCop 0 · Brakeman 0
