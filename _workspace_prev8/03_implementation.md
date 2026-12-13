# 03 구현 기록 — PWA 적용 + 백로그 재평가 (2026-12-12, Developer 절약 모드)

## 변경 파일

### 신규 (PWA 정적 파일 — PRD 13.4)
- `public/manifest.webmanifest` — name "인스타 댓글 봇" / short_name "인스타봇" / start_url "/" / display standalone / 배경 #f9fafb / 테마 #4f46e5 / 아이콘 192·512
- `public/sw.js` — 바닐라 SW. install 선캐시 없이 활성화, activate에서 옛 캐시 삭제(`imb-static-v1`). fetch: GET·같은 오리진만, `/up`·`/login`·`/session` 우회, `/assets/` cache-first(200만 put), navigate network-first(실패 시 캐시된 마지막 화면, 없으면 실패 재던짐). 비밀값 없음(SEC-004)
- `public/icon-192.png`(sips 192×192) · `public/icon-512.png`(icon.png 복사) · `public/apple-touch-icon.png`(sips 180×180)
- `test/integration/pwa_manifest_test.rb` — manifest 필드·sw.js 본문·아이콘 파일 존재·로그인 화면 head 태그 4건

### 수정
- `app/views/layouts/application.html.erb` — manifest link·theme-color·apple-touch-icon(/apple-touch-icon.png)·iOS 메타 3종·SW 등록 스크립트(catch 포함). apple-mobile-web-app-capable은 기존 존재. 로그인 전도 같은 레이아웃이라 이 파일 하나로 충분
- `app/controllers/bot_settings_controller.rb` — update에서 저장 전 `generate_backlog_replies` 이전값 기록, 저장 성공 + 끔→켬일 때만 `clear_backlog_skip_marks!`(Private 헬퍼): `bot_off_period`·`validity_expired` 2사유만 `update_all(skip_reason: nil, skip_at: nil)`. 저장 실패·유지·켬→끔은 소거 없음
- `app/views/bot_settings/_speed_scope_form.html.erb` — 스위치 설명에 "켜는 순간 이미 건너뛴 기간 밖 댓글의 기록을 지워 다시 답장을 만듭니다." 추가
- `test/controllers/bot_settings_controller_test.rb` — 백로그 재평가 4건 추가(off→on 소거+다른 사유 유지 / on 유지 무소거 / off→off 무소거 / 저장 실패 무소거)

## 검증 결과
- 변경분 테스트: 26 runs, 155 assertions, 0 failures, 0 errors(직렬화 래퍼 `tmp/rt.sh` 경유)
- `bin/rubocop`: 162 files, no offenses
- `bin/rails zeitwerk:check`: 통과
- 마이그레이션 불요(스키마 변경 없음) · 외부 API 호출 없음 · 커밋 안 함

## Phase 6 MINOR 수정 (2026-12-12)
- `BotSettingsController`의 백로그 건너뜁 소거 update_all을 `ReplyGenerations::ClearBacklogSkips` 서비스로 이동(컨트롤러는 끔→켬 조건·저장 성공 후 호출만 유지).
- `public/sw.js` navigation network-first를 `response.ok`일 때만 cache.put하도록 좁힘(에러·오프라인 화면 캐시 방지, 폴백 유지) + fetch 핸들러 주석 ①②③④를 실제 평가 순서에 맞게 교정.
- 검증: 테스트 26건 155단언 통과(bot_settings + pwa_manifest), `ReplyGenerations::ClearBacklogSkips` 로딩 확인, RuboCop 0 offense, `node --check sw.js` 통과.
