# Phase 5 — 리뷰 기록 (Reviewer-lite)

- 판정: **APPROVED** — BLOCKER 0·CRITICAL 0·WARNING 0·SUGGEST 1
- Rule ID 정합성: SEC-005 통과 — `previous_attempt_texts`의 유일 소비처 `previous_attempts_section`이 전부 `masked()`(멘션 치환+500자 절단) 경유, 프롬프트 외 노출 경로 0건(grep 1-hop), ZAi 클라이언트 로그는 본문 미기록. 500자 경계 잘림도 잔여 `@` 머리가 패턴에 걸려 마스킹됨. GEN-008·009·011·RPL-011 무변경 확인
- 엣지: `pluck` serialize 캐스팅을 Rails 8.1.4 gem 소스로 확인(`Serialized#deserialize` — Array 반환). history nil·빈 배열·키 누락·여러 행 중복·자리표시 문구 모두 안전. 재생성 시점(pending mark_hold! 후)과 프롬프트 조립 시점 정합
- 호출부: `Prompt#initialize` 신규 키워드 기본값 `[]` — 기존 호출부·테스트 43건 회귀 없음
- 재검증: 포커스 48 runs 202 assertions 0 failures·변경 파일 RuboCop 0
- SUGGEST(기록 이관): GEN-009 가드 재시도 때 첫 시도 문구는 '이미 시도한 문구' 섹션에 없고 사유만 guard_feedback으로 전달 — 계약(PRD 지시 ④는 '다시 생성' 범위) 위반 아님. 재시도 1회에서 같은 마무리 반복 여지 남음. 확장 원하면 첫 시도 문구를 프롬프트에 추가(테스트·상한 로직 영향 없음)
