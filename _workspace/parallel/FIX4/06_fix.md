# FIX4 — 06_fix.md

## 수정 요약
- `app/views/layouts/application.html.erb`: `<html>` 태그에 `data-turbo="false"` 추가 + ERB 주석 1줄(html 태그 위). Turbo Drive의 문서 방문만 비활성 — turbo-frame·Stimulus는 별개 동작 유지.
- 그 외 파일 변경 없음(stimulus manifest 미실행).

## 검증
- `bin/rubocop`: 165 files inspected, no offenses
- `bin/rails test test/controllers/dashboards_controller_test.rb`: 17 runs, 88 assertions, 0 failures, 0 errors, 0 skips
