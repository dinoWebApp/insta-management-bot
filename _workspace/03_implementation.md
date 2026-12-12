# 03_implementation.md — Batch D 3-S 통합 결선 (2026-12-12)

## 결선 내역

1. **마이그레이션 1개** — `db/migrate/20261212101507_add_auto_stopped_at_to_bot_settings.rb`: `bot_settings`에 `auto_stopped_at`(datetime) 추가. 개발 DB `db:migrate` + `db:test:prepare` 적용(열 추가 전용). 테스트 환경에서 `BotSetting.column_names.include?("auto_stopped_at")` = true 확인
2. **RPL-010 결선** — `app/models/bot_setting.rb` `stop!`을 `update!(enabled: false, auto_stopped_at: Time.current)`로. 자동 정지는 수집·학습·발송 모두 이 한 곳을 지나므로 단일 결선. `deliver_reply_service.rb`의 stop! 호출부는 수정 불요(호출만 확인). `DisableService`는 건드리지 않음(기존대로)
3. **routes** — `root "dashboards#show"`로 교체(임시 root 제거), `get "comment_inbox"`(index) + 행 작업 POST 7종(`approve`·`revise`·`reject`·`manual`·`regenerate`·`delete_posted`·`retry_send`, `/comment_inbox/:id/{action}`), `resource :bot_settings`(show·update) + member POST `enable`·`disable`
   - 시행착오 기록: 단수 `resource :comment_inbox, only: :index`는 `ArgumentError`(단수 resource에 index 없음). `resources :comment_inbox` + `as:`/`controller:` 옵션도 헬퍼가 `comment_inbox_index_path`로 고정돼 F8 계약(`comment_inbox_path`·`approve_comment_inbox_path(id)`)과 불일치 → get + `%w[...] each post` 명시 라우트로 결선
4. **내비(9.0)** — `app/views/layouts/application.html.erb` 헤더 내비 4항목: 대시보드(`/`)·댓글함(`/comment_inbox`)·봇 설정(`/bot_settings`)·인스타그램 연결(`/instagram_connection`), 로그아웃 버튼 기존 위치·스타일 유지
5. **출처 표시(F8 잔여)** — `_reply_area.html.erb`: `reply.model.present?`로 판정(model nil = 운영자 직접 작성, 있으면 AI — mode로 auto/승인 모드 구분). 기존은 mode만 봐서 운영자 작성이 "AI"로 표시되던 것을 수정
6. **F7↔F8 링크 호환** — F7 지표 카드 `status=pending`은 F8 탭 매핑에 없음(모르는 값은 all 처리) → `status=pending_approval`로 수정(`_metrics_cards.html.erb`). 나머지(unprocessed·posted·hold·failed)는 F8 값과 일치 확인
7. **계약 불일치 정리** — 위 5·6 외 추가 없음. F7·F8·F9 컨트롤러 액션명은 라우트와 전부 일치 확인

## 스모크 결과(테스트 환경, 외부 호출 없음)

- root가 `dashboards#show`로 연결됨 — 확인
- `stop!` 뒤 `auto_stopped_at` 기록 확인
- `EnableService`: 조건 미충족(가짜 환경)이면 ok=false로 켜지 않음(해제 안 함 — 설계대로), 조건 충족을 싱글턴 스텁으로 가정하면 ok=true + `auto_stopped_at=nil` 해제 + enabled=true — 확인
- `comment_inbox_path`·`approve_comment_inbox_path(id)` 등 헬퍼 존재 — 확인

## 게이트 결과

- `bin/rails db:migrate` + `db:test:prepare` — 통과
- `bin/rails zeitwerk:check` — All is good
- `bin/rubocop` — 151 files inspected, no offenses (0 에러)
- `RAILS_ENV=test tmp/rt.sh bin/rails test` — **515 runs, 2266 assertions, 0 failures, 0 errors, 0 skips**

## 주의 사항

- 테스트 추가는 7-P 몫 — 내비·root·신규 라우트·stop! 기록·출처 표시에 대한 T-SET/T-INBOX/T-DASH 보강 필요
- F7 뷰의 댓글함 링크는 리터럴 경로 유지(F8 파라미터 값과 일치 확인 완료, helper 전환은 선택 사항)
