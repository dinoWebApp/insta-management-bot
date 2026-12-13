# 03_implementation — 운영 장애 수정(프레임 SW 복원·승인 함 제외·스크롤/confirm)

## 변경 파일(6)
1. `config/routes.rb` — `get "dashboard_live" → dashboards#show`(as: :dashboard_live) 추가. 프레임 경로를 SW 복원 대상("/")과 분리(PRD 9.2·13.4)
2. `app/views/dashboards/show.html.erb` — 프레임 src `root_path` → `dashboard_live_path`
3. `public/sw.js` — `restoreLastPath`에 Turbo-Frame 헤더 요청 가드 추가(Turbo-Frame 있으면 networkFirstNavigation, 절대 복원 금지 — iOS Safari referrer 공란 302 프레임 빔 실측 대응)
4. `app/controllers/dashboards_controller.rb` — `bot_pending_replies` private 추출(@pending_count·@pending_replies·approve_all 3곳 재사용). 운영자 대댓글(author_kind: "owner", parent_id 존재)이 달린 댓글의 pending 답글 제외(RPL-001·004 정합화). NOT IN NULL 방지 위해 서브쿼리 `where.not(parent_id: nil)`
5. `app/views/layouts/application.html.erb` — 공용 module script에 F-D confirm(submit capture, data-turbo-confirm 재사용) + F-C 스크롤 복원(제출 시 sessionStorage 저장, pageshow 복원) 추가. Turbo Drive off 환경 대응
6. `test/controllers/dashboards_controller_test.rb` — 프레임 src 단언 추가 + 신규 테스트(운영자 대댓글 단 댓글의 pending 답글 승인 함·approve_all 제외, 정상 pending 1건 유지)

## 검증
- `node --check public/sw.js` — 통과
- `bin/rubocop` — 165 files, no offenses
- `bin/rails test test/controllers/dashboards_controller_test.rb` — 18 runs, 107 assertions, 0 failures, 0 errors

## 적용 Rule ID
- PRD 9.2·13.4(프레임 경로 분리·SW 복원 가드), RPL-001·RPL-004(승인 대기 함 제외 — 발송 안전은 기존 직전 확인 유지)

## 비고
- `assigns`는 rails-controller-testing 젬 분리로 미사용 — 배지 문구·approve_all 결과로 검증
- '오늘 생성된 답글' 카드는 제외된 답글도 이력으로 표시(의도된 동작 — RPL-011)

## Phase 3 — 대시보드 live 프레임 fetch 교체 재설계(2026-12-13)

- `app/views/dashboards/show.html.erb`: turbo_frame_tag에서 `src: dashboard_live_path` 제거(Turbo 자동 로드 제거 — iOS Safari 빔 프레임 방지), 주석 갱신
- `app/javascript/controllers/dashboard_refresh_controller.js`: `frameTarget.reload()` → 60초마다 `/dashboard_live` fetch, `turbo-frame#dashboard_live` 파싱해 innerHTML만 교체. 실패(네트워크·non-OK·파싱) 시 아무것도 교체하지 않음(PRD 9.2). hidden 가드·clearInterval 유지
- `test/controllers/dashboards_controller_test.rb`: src 단언 → `assert_select "turbo-frame#dashboard_live[src]", count: 0` 교체, controller/target 단언·dashboard_live_path 테스트 유지
- 검증: node --check 통과 · rubocop 165 files no offenses · dashboards_controller_test 20 runs 112 assertions 0 failures
