# 플랜 — 답방 대기 목록 정렬 변경(오래된 댓글부터)(2026-12-28)

- 모드: 절약(lite) · 규모: **Fast** · 배치 이름: 답방 정렬 오름차순

## 요청

답방 목록 정렬을 댓글 단 시간 기준 오름차순(오래된 댓글부터)으로 — 답방이 가장 밀린 계정부터 처리하도록.

## 설계

1. `app/queries/reciprocal_visits/accounts_query.rb` — 정렬만 변경:
   - 대기 rows: `last_commented_at` **오름차순**(기존 내림차순)
   - 완료 rows: 기존 유지(내림차순 — 접힘 섹션)
   - "대기 먼저" 구조는 유지
2. 테스트 — `accounts_query_test.rb` 정렬 케이스 기대값 갱신(오래된 것이 첫 행)+새 댓글 자동 재대기 계정의 위치 확인
3. PRD 9.6 — "정렬: 대기 먼저·마지막 댓글 최신순" → "오래된 댓글부터"(오케스트레이터)

## 검증

- 스코프: 쿼리 테스트(RAILS_ENV=test·tmp/rt.sh) + `bin/rubocop` · 게이트: 전체 테스트·RuboCop·Brakeman
