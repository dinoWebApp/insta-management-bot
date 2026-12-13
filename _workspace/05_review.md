# Phase 5 — 리뷰 기록 (Reviewer-lite)

- 판정: **APPROVED** — BLOCKER 0 · CRITICAL 0 · WARNING 1(즉시 반영)
- Rule ID: PRD 9.2 문구와 구현 정확 일치·DSH-001·RPL-001 무변경·SEC-001(dashboard_live 로그인 요구 — 비로그인 302 단언 존재)
- 세션 만료 경로: 302→fetch가 /login HTML로 따라가 ok=true가 되어도 프레임 미스 → 교체 스킵(이중 방어)·파싱·네트워크 실패 try/catch 흡수 — **빈 프레임 구조적으로 불가능**(이전 reload() 실패 모드 제거)
- SW 무관성: 일반 fetch(mode cors)는 SW fetch 핸들러 미개입(assets·navigate만 respondWith) — 이전 Turbo-Frame 헤더 가드는 잉여(무해 이중 안전)
- 1-hop: confirm·스크롤 핸들러는 document 캡처라 innerHTML 교체와 무관·컨트롤러는 프레임 요소 자체에 연결되어 내부 교체 후에도 타이머 생존·DOMParser inert(innerHTML에 script 미실행 — XSS 무위험)·교체 후 폼 CSRF는 새 토큰 정합
- **WARNING(즉시 반영)**: 60초 갱신이 프레임 안 운영자 진행 중 입력을 지움(_revise_form textarea 초안·details 펼침 — RPL-011 수정 UX) → refresh 시작에 상호작용 가드(activeElement 포함·details[open] 시 스킵)
- 재검증: 20 runs 112 assertions 0 failures·node --check 통과
