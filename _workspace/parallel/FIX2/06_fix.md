# FIX2 — Phase 6 회귀 수정 (Phase 8 브라우저 실측 결함 2건)

## 수정 파일 (2개만)

### 결함 A — `public/sw.js`: 사이드바 대시보드(/) 접근이 복원에 가로챔
- `restoreLastPath(request)`의 `idbGet` 앞에 `sec-fetch-site` 가드 추가
  - `same-origin`(화면 안 링크)·`reload`(새로고침)는 network-first로 통과
  - `none`(주소창·PWA 시작)만 last_path 복원
  - 헤더 없는 환경(`fetchSite`가 null)은 기존 동작(복원) 유지
- 상단 주석에 복원 대상 좁힘 내용 추가

### 결함 B — `app/javascript/controllers/index.js`: stimulus:manifest:update가 덮어써 404 → application.js 전체 실패 → Turbo Drive 꺼짐
- auto-generated 상대 import 형태를 bare import + eager 로딩 형태로 복원(git HEAD 기준)
  ```js
  import { application } from "controllers/application"
  import { eagerLoadControllersFrom } from "@hotwired/stimulus-loading"
  eagerLoadControllersFrom("controllers", application)
  ```
- dashboard-refresh는 eager 자동 등록으로 충분 — 수동 register 제거
- 식별자 확인: `dashboards/show.html.erb`의 `data-controller="dashboard-refresh"` ↔ `dashboard_refresh_controller.js` 파일명 변환(`dashboard-refresh`) 일치 확인
- `config/importmap.rb`의 `pin_all_from "app/javascript/controllers", under: "controllers"`로 bare import `controllers/application` resolve 확인
- 이후 `stimulus:manifest:update`·`apply` 재실행 금지(이 파일 재생성 시 덮어써짐)

## 검증 결과

| 명령 | 결과 |
|---|---|
| `node --check public/sw.js` | 통과 |
| `node --check app/javascript/controllers/index.js` | 통과 |
| `bin/rubocop` | 통과 — 165 files, no offenses |
| `bin/rails test test/controllers/dashboards_controller_test.rb` | 통과 — 17 runs, 88 assertions, 0 failures |
