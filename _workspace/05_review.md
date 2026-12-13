# Phase 5 — 리뷰 기록 (Reviewer-lite)

- 판정: **APPROVED** — BLOCKER 0 · CRITICAL 0 · WARNING 2(즉시 반영)
- 통과: 호출 위치 계약 정확(restore 후·가드 전) — 가드가 보정된 최종 문구 검사(길이 초과는 GEN-007 → 재생성 → 보류 실증)·GEN-008도 보정 문구 기준·URL·사실 단정 검사 무영향·RPL-001·ACC-005 무변경·MENTION_PLACEHOLDER와 음식 키워드 충돌 없음(SEC-005 정합)·hold/failed 경로는 자리표시 문구라 보정 미적용(계약)
- 엣지: 마지막 이모지 교체 regex 직접 실행 검증 — "… ❤️🤲" → "… ❤️🥩"(운영 케이스 해소)·"❤️"(U+2764+FE0F) 통째 교체·keycap·피부톤 교체 실패 시 공백+추가 안전 폴백·재시도 멱등(include 가드)·RegenerateReply도 규칙 적용(generate_for_comment 재사용)
- 영향: 신규 private 1·상수 1·호출 1줄 전부 — 기존 계약 불변·previous_attempt_texts·recent_posted_texts·발송 본문이 보정 문구 일관 참조
- **W1**: "촌" 키워드 — 음식 단어 아님·PRD 매핑에도 없는 코드-only(부정 맵 문구 오검출 여지 — 봇 생성 확률 사실상 0이라 수용 가능하나 제거 권고) → Phase 6에서 제거
- **W2**: ZWJ 복합 이모지(👩‍🍳) 꼬리 부분 교체 — 불완전 시퀀스 잔존(외관만·수용 가능) → 교체 regex ZWJ 시퀀스 전체 확장으로 Phase 6 반영
- 재검증: 54 runs 213 assertions 0 failures(직렬)·테스트 5건이 계약 4분기 단언 — ZWJ·촌 회귀 테스트 2건 Phase 6에 동반
