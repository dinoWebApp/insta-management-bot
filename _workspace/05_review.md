# Phase 5 — 리뷰 기록 (Reviewer-lite)

- 판정: **APPROVED** — BLOCKER 0 · CRITICAL 0 · WARNING 2(비차단) · 테스트 보강 제안 1
- 통과: RPL-001(bot_pending_replies로 승인 대상 축소 — 미승인 발송 여지 감소)·SEC-001(dashboard_live도 require_login 상속 — skip 없음)·RPL-004(직전 owner_replied? 유지 — 제외된 pending도 어떤 경로든 target_gone 마감·이중 발송 불가)·SQL 파라미터 바인딩(인젝션 무관)·NOT IN NULL 함정 회피
- ② 영구 잔존 판정: 제외된 pending의 자동 재생성은 exists?로 차단·Regenerate는 hold 후 already_answered 실패로 깨끗·유니크 경합 없음 — 충돌 없음
- 댓글함 pending_approval 탭은 기존부터 같은 owner-answered 제외(InboxQuery W3 SQL) — **대시보드·댓글함 카운트 정합**(이번 변경이 오히려 정합화)
- SW 가드: 경로 분리(주 수정) + Turbo-Frame 헤더 가드(이중 방어) — GET 전용이라 root와 동등
- **W1(우선 반영)**: confirm 핸들러가 form 속성만 읽어 `form.submit ...`(속성이 submitter에) 형태인 **직접 작성 발송 확인 3곳(_row_actions:35·53·65)이 미동작** — event.submitter 지원으로 수정
- W2(기록 이관): 제외된 pending의 UI 해소 경로 없음(DB 잔존) — 발송·재생성·유일성 안전, 다음 배치에서 "stale pending → hold 정리" 또는 owner_answered 행에 거절 액션 검토
- 테스트 보강: GET /dashboard_live 직접 단언(비로그인→login·로그인→200) — Phase 6에 동반
