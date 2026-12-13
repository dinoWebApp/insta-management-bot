# Phase 5 — 리뷰 기록 (Reviewer-lite)

- 판정: **APPROVED** — BLOCKER 0 · CRITICAL 0 · WARNING 0
- Rule ID: DSH-002(수치·목록 역할 분리 PRD 명시)·DSH-003(지표·경고 동일 상수 참조 — 수치 정합)·RPL-011(집계 제외만·이력 행 보존 단언)·GEN-011(부분 유니크 인덱스로 pending_now 무필터 정당)·PRD 9.2 계약 문자 일치
- 엣지: 상관 서브쿼리 외부 참조 SQLite 실행 확인(제외 0·포함 1 정확)·where.not(문자열)는 NOT(EXISTS)와 동치·posted→재실패 경로 카운트 복귀(경계 테스트 존재)·posting 과도 상태 미제외는 PRD 문구와 일치하는 허용 오차
- 영향: 호출부 컨트롤러 1곳+경고 쿼리 1곳뿐·Result·뷰 무변경·기존 23건 전부 통과(회귀 없음)·Brakeman 0(파라미터 없는 문자열 상수)
- 재검증: 23 runs 41 assertions 0 failures·RuboCop 4파일 0
