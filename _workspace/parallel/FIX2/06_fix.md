# FIX2 Phase 6 — 최소 수정 결과

## 수정 1 — confirm 핸들러 submitter 지원
- `app/views/layouts/application.html.erb`: submit 캡처 핸들러의 message 취득을 `event.submitter` 우선(`data-turbo-confirm`이 버튼에 붙는 `form.submit ...` 형태 지원) + form 속성 폴백으로 교체. 주석에 "submitter(버튼)와 form 양쪽 속성 지원" 명시. 효과: `_row_actions.html.erb`의 공개 발송 액션 3곳(35·53·65행) 확인 대화상자 동작.

## 수정 2 — dashboard_live 진입점 단언 2건
- `test/controllers/dashboards_controller_test.rb`: 비로그인 `get dashboard_live_path` → 리다이렉트+login_path 단언(기존 스타일 `:redirect` — 인증 concern이 302로 응답, `:see_other` 단언은 1회 실패 후 기존 스타일로 정정), 로그인 후 `:success` + `turbo-frame#dashboard_live` 존재 단언. (SEC-001)

## 검증
- `node --check dashboard_refresh_controller.js` — 문제 없음(에러 출력 없음)
- `bin/rubocop` — 165 files, no offenses
- `bin/rails test test/controllers/dashboards_controller_test.rb` — **20 runs, 113 assertions, 0 failures, 0 errors, 0 skips**

## 변경 파일
- app/views/layouts/application.html.erb
- test/controllers/dashboards_controller_test.rb
