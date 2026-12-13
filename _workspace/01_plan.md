# 플랜 — 운영 피드백 3건: 이모지 맥락·PWA 시작 화면 복원·대시보드 부분 갱신

- 날짜: 2026-12-13 · 모드: 절약(lite) · 규모: **Standard** · 배치 이름: 운영 피드백 3건(이모지·PWA 복원·부분 갱신)
- 진단(오케스트레이터 코드 확인 완료):
  1. 이모지: "고기파티" 댓글에 만두 🥟 — 프롬프트에 이모지·내용 정합 지시 없음
  2. 댓글함→대시보드 자동 이동: iOS PWA가 백그라운드 회수 후 앱 재시작 시 `start_url("/")`(=대시보드)부터 다시 열어서(폴링·리다이렉트 아님)
  3. 대시보드는 `meta http-equiv="refresh" content="60"`로 페이지 전체 새로고침(4단계 유산) — 댓글함엔 없음

## 태스크 설계

### T1 이모지 맥락 지시 — `app/services/reply_generations/generate_reply_service.rb`
- 시스템 프롬프트 다양성 블록(현재 "같은 시작말·구조·이모지 반복 금지" 문단)에 추가: "이모지를 쓸 때는 댓글·게시글 내용과 맞는 것만 쓴다(예: 음식 언급에는 그 음식 계열 이모지). 내용과 무관한 이모지를 장식으로 붙이지 않는다."
- 테스트 1건: 시스템 프롬프트에 지시 문구 포함 단언
- PRD 10.2 다양성·품질 지시에 문서화

### T2 PWA 시작 화면 복원 — `public/sw.js` + `app/views/layouts/application.html.erb`
- 레이아웃 SW 등록 스크립트: 페이지 로드 시 현재 경로를 IndexedDB(예: DB "imb-nav", store "kv", key "last_path")에 기록. `/login`·`/session`·`/up` 시작 경로는 기록 생략
- sw.js: navigate 요청 중 `pathname === "/"`이고 기록된 last_path가 "/"가 아니면 `Response.redirect(last_path, 302)`. IndexedDB 읽기 실패·last_path 없으면 통과. redirect 응답은 캐시에 넣지 않는다
- 목적: iOS PWA 프로세스 회수 → 재시작 시 마지막 화면(댓글함) 복원. OS가 start_url로 여는 것은 막을 수 없으므로 SW 리다이렉트로 복원
- 서버 리다이렉트 아님·비밀값 없음(SEC-004). last_path가 로그인 필요 화면이면 서버 SEC-001이 /login으로 보내므로 안전
- 테스트: JS라 minitest 대상 아님 — Phase 8 브라우저 검증으로

### T3 대시보드 부분 갱신 — `app/views/dashboards/show.html.erb` + `test/controllers/dashboards_controller_test.rb`
- `<meta http-equiv="refresh" content="60">` 제거(레이아웃 head content_for 블록 포함)
- 경고·안내·상태 카드·지표·승인 대기 함·오늘 목록 전체를 `<%= turbo_frame_tag "dashboard_live", src: dashboards_path, refresh: "60" %>`로 감싼다(같은 URL 프레임 — Turbo가 응답에서 프레임만 추출해 교체, 페이지 리로드 없음. Turbo 2.0.23 refresh 지원 확인 완료)
- 프레임 바깥의 "60초마다 자동 갱신" 안내 문구 유지(문구 조정 가능: "60초마다 화면이 저절로 바뀌지 않고 내용만 갱신됩니다" 수준)
- dashboards_controller_test L40의 meta refresh 단언을 turbo-frame 존재 단언으로 교체
- 컨트롤러·라우트 무변경. 세션 만료 시 프레임이 로그인 HTML로 교체될 수 있음은 기존 meta refresh와 동일한 동작(회귀 아님 — 기록)

## 대상 파일·Rule ID

| 파일 | 태스크 |
|:---|:---|
| `app/services/reply_generations/generate_reply_service.rb` | T1 |
| `test/services/reply_generations/generate_reply_service_test.rb` | T1 |
| `public/sw.js` | T2 |
| `app/views/layouts/application.html.erb` | T2 |
| `app/views/dashboards/show.html.erb` | T3 |
| `test/controllers/dashboards_controller_test.rb` | T3 |
| `PRD.md` 10.2·13.4·9.2 | 문서화(오케스트레이터 직접) |

- Rule ID: PRD 10.2(다양성·품질 지시)·13.4(PWA)·9.2(대시보드) — 신규 Rule ID 없음(기존 지시 확장·화면 동작 개선). SEC-001(로그인 필수 — 복원 경로도 서버 인증 통과)·SEC-004(SW에 비밀값 없음)

## 파이프라인·검증

- Standard: Phase 2(PRD) → Phase 3 Developer-lite 1명(3 태스크 직렬 + 변경분 단위 테스트) → Phase 5 Reviewer-lite → 게이트(오케스트레이터) → Phase 8 브라우저 검증(SW 리다이렉트·프레임 구조·Tailwind 빌드 불필요 — 신규 클래스 없음) → Phase 9
- 리스크: SW IndexedDB 코드의 브라우저 호환(Safari 14+ IndexedDB in SW 지원 — iOS 15+ OK)·프레임 refresh 주기가 탭 백그라운드 시 자동 중지(Turbo visibility 동작 — 문제 없음)
