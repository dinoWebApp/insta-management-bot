# Phase 3 구현 기록 — 운영 피드백 3건(이모지·PWA 복원·부분 갱신)

- 날짜: 2026-12-13 · Standard(절약) · Developer-lite · 검증: RuboCop 165 files 0 offenses · 테스트 66 runs(292 assertions) 0 failures 0 errors

## 변경 파일

1. `app/services/reply_generations/generate_reply_service.rb` (T1, PRD 10.2)
   - Prompt#system 다양성 문단 뒤에 이모지·내용 정합 지시 1문장 추가(음식 계열 예시·무관한 장식 이모지 금지)
2. `test/services/reply_generations/generate_reply_service_test.rb` (T1)
   - "시스템 프롬프트에 이모지·내용 정합 지시가 들어간다(10.2)" 테스트 추가 — 지시 문구 2건 단언
3. `public/sw.js` (T2, PRD 13.4)
   - navigate 중 `path === "/"`이면 `restoreLastPath()`: IndexedDB("imb-nav"/"kv", key "last_path") 값이 있고 "/"가 아니면 `Response.redirect(last_path, 302)`. redirect는 캐시에 넣지 않음
   - idb helpers(open/get/set 3개, try-catch 안전 실패 — SW에 localStorage 불가). BYPASS·assets·network-first 로직 무변경
4. `app/views/layouts/application.html.erb` (T2)
   - SW 등록 module script 안에 `recordLastPath()` 추가: 초기 1회 + `turbo:load`마다 같은 DB에 `location.pathname` 기록. 제외 경로 `/login /session /up /manifest.json /sw.js`(startsWith). try-catch 유지
5. `app/views/dashboards/show.html.erb` (T3, PRD 9.2)
   - meta refresh content_for 블록 제거. 경고~오늘 목록 전체를 `<%= turbo_frame_tag "dashboard_live", src: root_path, refresh: "60" %>`로 감쌈. 승인 대기 함 조건(approval if)은 프레임 안 유지. "60초마다 자동 갱신" 안내 문구는 프레임 바깥 유지
6. `test/controllers/dashboards_controller_test.rb` (T3)
   - meta refresh 단언을 `assert_select "turbo-frame#dashboard_live[refresh]"`로 교체(테스트명·주석 갱신)

## 구현 중 정정

- 브리핑의 `dashboards_path`는 존재하지 않는 라우트(대시보드는 `root "dashboards#show"`) — 첫 실행에서 14 errors, 프레임 src를 `root_path`로 수정 후 통과

## 체크리스트

- [x] PRD 10.2·13.4·9.2 계약 반영 / Rule ID 인용(SEC-001 복원 경로 서버 인증·SEC-004 SW 비밀값 없음)
- [x] 5개 파일만 수정(컨트롤러·라우트·PRD 무변경), Tailwind 신규 클래스 없음
- [x] ERB·JS 2칸 들여쓰기, node --check public/sw.js 통과
- [x] 외부 API 실호출 없음

## 검증

- `bin/rubocop` — 165 files, no offenses
- `node --check public/sw.js` — 통과
- `bin/rails test test/services/reply_generations/generate_reply_service_test.rb test/controllers/dashboards_controller_test.rb` — 66 runs, 292 assertions, 0 failures, 0 errors
- sw.js·레이아웃 JS 브라우저 실행 검증은 Phase 8(오케스트레이터)
