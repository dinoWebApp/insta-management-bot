# 06_fix.md — 리뷰 지점 최소 수정(B-1·C-1·C-2)

## B-1 (BLOCKER) — public/sw.js
- `Response.redirect(lastPath, 302)` → `Response.redirect(new URL(lastPath, self.location.origin), 302)` (84행 부근 한 줄). 상대 경로 TypeError 해소.

## C-1 (CRITICAL) — 부분 갱신 재구현
- 신규 `app/javascript/controllers/dashboard_refresh_controller.js`: frame target, connect에서 60초 setInterval → 틱마다 `document.hidden`이면 건너뛰고 아니면 `frameTarget.reload()`, disconnect에서 clearInterval. 계약 주석(PRD 9.2 부분 갱신) 포함.
- `show.html.erb`: turbo_frame_tag에서 `refresh: "60"` 제거, `data: { controller: "dashboard-refresh", dashboard_refresh_target: "frame" }` 추가. **src+인라인 콘텐츠 구조 유지 판단 근거**: 자기 닫는 프레임으로 바꾸면 show 액션 응답(페이지와 프레임이 같은 파일)의 dashboard_live 프레임이 비어 콘텐츠가 사라진다. `reload()`는 src가 있어야 동작하므로 `src: root_path` 유지 — 초기 1회 이중 fetch(쿼리 2회)는 수용, 60초마다 1회 요청은 기존 meta refresh와 동일 부하. 리뷰 부수 권고(이중 fetch 정리)는 reload() 요구사항과 상충해 유지.
- `dashboards_controller_test.rb`: `refresh` 속성 단언 삭제 → `data-controller='dashboard-refresh'`·`data-dashboard-refresh-target='frame'` 단언 2건.
- `bin/rails stimulus:manifest:update` 실행(명령어가 update로 개명됨) — `config/importmap.rb`는 `pin_all_from "app/javascript/controllers"`가 이미 전 컨트롤러를 커버해 diff 없음(변경 불필요 확인). index.js eager 로딩으로 등록 수정 불필요.

## C-2 (CRITICAL) — 프레임 내 링크·폼 전체 이동 복원
`data: { turbo_frame: "_top" }` 부여:
- _metrics_cards.html.erb — 지표 카드 link_to 1건
- _today_comments.html.erb / _today_replies.html.erb — '전체 보기' 각 1건
- _pending_inbox.html.erb — '승인하고 발송' button_to(기존 data 해시에 turbo_frame 병합)·'댓글함에서 전체 보기' link_to
- _warnings.html.erb — '이동해서 확인' link_to
- _onboarding_guide.html.erb — 이동 link_to
- _connection_status_card.html.erb — 이동 link_to
- _bot_status_card.html.erb — 모드 전환 button_to 2건
- comment_inboxes/_revise_form.html.erb — form_with(대시보드 프레임 내에서도 렌더됨, 댓글함에서는 _top 무해)
- details 접힘은 브라우저 기본 동작이라 수정 없음.

## 검증 결과
- `bin/rubocop`: 165 files, no offenses
- `node --check public/sw.js`: OK
- `bin/rails test dashboards_controller_test.rb generate_reply_service_test.rb`: 66 runs, 294 assertions, 0 failures, 0 errors
