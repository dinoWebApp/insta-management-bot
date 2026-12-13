# Phase 5 — 리뷰 기록 (Reviewer-lite)

- 판정: **CHANGES_REQUESTED** — BLOCKER 1 · CRITICAL 2 · WARNING 0
- **B-1 BLOCKER** `public/sw.js:84`: `Response.redirect(lastPath, 302)` — last_path가 상대 경로라 TypeError, "/" 네비게이션 전체 실패(복원 기능이 노리는 시나리오마다 오류 화면). 수정: `new URL(lastPath, self.location.origin)` 래핑
- **C-1 CRITICAL** `dashboards/show.html.erb`: Turbo 8 번들 소스에서 refresh 속성은 `morph` 동등 비교 전용 — `refresh="60"` 초 스케줄러 없음, 자동 갱신 무동작. 테스트도 속성 존재만 봐 무효 통과. 수정: Stimulus 컨트롤러(60초 타이머 + frame.reload(), document.hidden 가드)
- **C-2 CRITICAL** 프레임 내부 링크·폼 전반: Turbo Frame 스코프로 열려(응답에 프레임 없음 → 무시) 지표 카드(DSH-002)·전체 보기·경고 이동(DSH-003)·온보딩(DSH-004)·모드 전환·revise POST(RPL-011)·승인 flash가 무반응/무표시. 수정: 링크·폼·button_to에 `data: { turbo_frame: "_top" }`(파셜 6종+revise_form)
- 통과: T1 이모지 지시(10.2⑤) 이상 없음·SEC-001 복원 경로 서버 가드·SEC-004 pathname만 기록·idbGet 예외 안전·세션 만료 302 무해
- 오케스트레이터 반성: Phase 1에서 "Turbo 2.0.23 refresh 지원 확인 완료"는 gem asset에 문자열 존재만 본 부정확한 확인이었음 — 리뷰어가 번들 소스 실독으로 바로잡음. SW redirect도 위임 브리핑에서 사전 지적했으나 Developer가 미반영(Phase 6 지시로 해소)

## 재리뷰 (루프 1/2) — APPROVED

- BLOCKER 0·CRITICAL 0 — B-1(절대 URL 래핑·302·비캐시·루프 방지·폴백)·C-1(Stimulus 60초·hidden 가드·누수 없음·src+인라인 유지 판단 정당)·C-2(11건 전수 커버·잔존 링크 0) 해소 확인
- T1·SEC-001·SEC-004·Stimulus 등록(index.js 명시 등록·pin_all_from 커버) 확인
- 재검증: 스코프 66 runs 294 assertions 0 failures·**전체 657 runs 2,928 assertions 0 failures**(Reviewer 직접 실행)·RuboCop 0·node --check OK
- 기록(WARNING 이하): ① 대시보드 테스트 간헐 플레이크(병렬 8 워커 — CollectionTestData.create_comment! RecordInvalid, diff 무관·PARALLEL_WORKERS=1에서 0건 — 직렬 게이트에서 재확인) ② SW 선택 경화(startsWith("//") 가드 — 현재 무해) ③ 레이아웃 제외 목록 /manifest.json 경로 불일치(무해 — 매니페스트는 navigate 아님)
- Phase 8 확인 항목(Reviewer 제안): ① 60초 후 전체 새로고침 없이 프레임만 갱신 ② 프레임 안 작업이 전체 이동+flash로 동작 ③ PWA 재시작 시 / → 마지막 화면 302 복원
