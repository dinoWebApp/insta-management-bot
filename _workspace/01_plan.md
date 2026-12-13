# 플랜 — 운영 장애·불편 4건: 대시보드 빔·승인 대기 함 정리·스크롤·confirm

- 날짜: 2026-12-13 · 모드: 절약(lite) · 규모: **Standard** · 배치 이름: 운영 피드백 4건(대시보드 빔·승인 함·스크롤·confirm)
- 운영 실측(2026-12-13 14:05 배포 9569d11 직후):
  1. **대시보드 내용 아예 소실**(제목·안내 문구만 표시 — 프레임 빔)
  2. 운영자가 직접 대댓글 단 댓글이 대시보드 승인 대기 함에 보임(댓글함은 "운영자 직접 답변" 표시)
  3. 댓글함 "승인하고 발송" 후 스크롤 최상단으로 이동
  4. 한 댓글 발송 중에 다른 댓글 승인 클릭 시 confirm 미표시·스크롤만 이동(다시 눌러야 confirm)

## 원인 진단(오케스트레이터 코드·실측 확인 완료)

1. **프레임 src와 SW 복원 충돌**: 프레임 src가 `/`라 프레임 fetch도 SW의 `/` 복원 분기로 들어감 — 운영 브라우저(iOS Safari)에서 프레임 fetch의 referrer가 비어 복원 조건에 걸리고, `last_path`가 다른 화면이면 302로 다른 화면 HTML을 받아 `dashboard_live` 프레임 미스 → **프레임 빔**. IAB 실측에서는 referrer가 있어 재현 안 됐던 것(환경 차이).
2. **pending 조회 무조건 전체**: `InstagramReply.where(status: "pending")` — 댓글에 운영자 대댓글이 생긴 뒤에도 pending 봇 답글이 승인 대기 함에 표시. 발송 자체는 RPL-004 직전 확인(`owner_replied?`)이 막아 데이터 안전 — 표시·전체 승인의 제품 규칙 문제.
3. **전통 제출의 스크롤 리셋**: Turbo Drive off(html data-turbo="false")라 폼이 전체 페이지 이동 — 목록 재렌더 후 스크롤 top.
4. **turbo_confirm은 Drive 인터셉트 기능**: Drive off라 Turbo가 confirm을 안 띄움 — 첫 제출 처리 중 클릭은 confirm 없이 제출되는 등 불안정.

## 수정 설계

### F-A 프레임과 SW 복원 분리(운영 장애 해소 — 최우선)
- `config/routes.rb`: `get "dashboard_live", to: "dashboards#show", as: :dashboard_live` 1줄 추가(같은 show 액션 — 컨트롤러 무변경)
- `app/views/dashboards/show.html.erb`: 프레임 `src: dashboard_live_path` — 프레임 fetch URL이 `/`가 아니므로 SW 복원 분기와 원천 분리
- `public/sw.js`: `restoreLastPath`에 보강 가드 — `request.headers.get("Turbo-Frame")`이 있으면(Turbo Frame 요청 표준 헤더) networkFirst로 통과(프레임 요청은 절대 복원 금지 — 이중 안전)

### F-B 승인 대기 함에서 운영자 직접 답변 제외
- `app/controllers/dashboards_controller.rb`: pending 조회(`@pending_count`·`@pending_replies`·`approve_all`)에 운영자 대댓글 존재 댓글 제외 —
  `where.not(instagram_comments: { id: InstagramComment.by_kind("owner").select(:parent_id) })` (joins(:instagram_comment)와 결합)
- 발송 안전은 RPL-004 직전 확인(기존)이 유지 — 이번은 표시·전체 승인의 규칙 정합화

### F-C 스크롤 복원 + F-D confirm 보강(레이아웃 공용 JS)
- `app/views/layouts/application.html.erb` module script에 추가:
  1. **confirm 핸들러**: `document.addEventListener("submit", handler, true)`(capture) — `data-turbo-confirm` 속성을 읽어 `window.confirm` — 취소 시 preventDefault. Turbo Drive off와 무관하게 확실히 동작(기존 뷰의 data-turbo-confirm 속성 재사용 — 뷰 변경 불필요)
  2. **스크롤 복원**: `submit`(capture)에서 폼이 있는 페이지의 `sessionStorage["imb_scroll:" + location.pathname] = scrollY` 저장, `pageshow`에서 같은 path면 scrollTo 복원(로그인 등 다른 이동은 path 불일치로 미적용)
- 대시보드 프레임 갱신(60초)은 페이지 이동이 아니라 미적용 — 프레임 유지

## 대상 파일·Rule ID

| 파일 | 태스크 |
|:---|:---|
| `config/routes.rb` | F-A(공유 파일 — 단 1회) |
| `app/views/dashboards/show.html.erb` | F-A |
| `public/sw.js` | F-A 보강 |
| `app/controllers/dashboards_controller.rb` | F-B |
| `app/views/layouts/application.html.erb` | F-C·F-D |
| `test/controllers/dashboards_controller_test.rb` | F-A·F-B 단언 갱신 |
| `PRD.md` 9.2·13.4 | 문서화(오케스트레이터) |

- Rule ID: RPL-001(승인 모드 — 승인한 답글만), RPL-004(직전 확인 — 기존 유지), GEN-011(활성 1행 — 무변경), DSH-003(경고만 — 무변경), 9.2(부분 갱신 계약 갱신 — 프레임 src 분리 명시), 13.4(복원 가드 보강 명시)

## 파이프라인·검증

- Standard: Phase 2(PRD) → Phase 3 Developer-lite(routes·뷰·SW·컨트롤러·레이아웃 + 단위 테스트) → Phase 5 Reviewer-lite → 게이트 → Phase 8 브라우저 실측(대시보드 프레임 로드·confirm·스크롤 복원 — IAB 실측 한계 명시) → Phase 9
- 리스크: iOS Safari 실측은 IAB로 재현 불가(운영 확인 운영자 몫) — Turbo-Frame 헤더·referrer 이중 가드로 안전 쪽 설계. routes 공유 파일은 이번 배치에서 단 1회 수정.
