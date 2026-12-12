# F7 대시보드 구현 기록 (Batch D 3-P, 2026-12-12)

## 변경 파일 (전부 신규)

- `app/controllers/dashboards_controller.rb` — `show`. `@connection`, `@metrics`, `@warnings`, `@bot_setting`, `@collection_status`(CommentCollections::StatusQuery 재사용), `@tone_summary`(ToneLearnings::SummaryQuery 재사용), `@today_comments`, `@today_replies`, `@onboarding_step`
- `app/views/dashboards/show.html.erb` — head에 `<meta http-equiv="refresh" content="60">`
- 파셜: `_warnings` · `_onboarding_guide` · `_bot_status_card` · `_connection_status_card` · `_metrics_cards` · `_today_comments` · `_today_replies`
- `app/queries/dashboards/today_metrics_query.rb`
- `app/queries/dashboards/warnings_query.rb`

## TodayMetricsQuery — `new(now: Time.current).call` → Struct(keyword_init)

| 필드 | 정의 | DSH-001 기준 |
|---|---|---|
| new_comments | `InstagramComment.where(created_at: 오늘 0시..)` 전체(대댓글 포함) | 오늘 created_at(KST) |
| posted_today | `InstagramReply.where(status: "posted", posted_at: 오늘..)` | 오늘 posted_at |
| pending_now | `InstagramReply.where(status: "pending")` 현재 건수 | — |
| hold_now | `InstagramReply.where(status: "hold")` 현재 건수 | — |
| failed_today | `InstagramReply.where(status: "failed", updated_at: 오늘..)` | 실패 마감 시각 열이 없어 updated_at(상태 전이 시각) 대체 — 쿼리 주석에 명시 |

## WarningsQuery — `new(now: Time.current).call` → `Item` Struct 배열(kind·message·path)

순서: 연결 오류(`/instagram_connection`) → 연결 확인 실패(`/instagram_connection`) → 계정 제한 자동 정지(`/bot_settings`, `auto_stopped_at.present?`) → 수집 정지(`/instagram_connection`, `CollectionState.current.paused?(at:)`, 연결 있을 때만) → AI 키 미등록(`/bot_settings`, `!ZAi::Client.configured?`) → 실패 누적(`/comment_inbox?status=failed`, 오늘 failed ≥ 5 — 상수 `FAILED_TODAY_THRESHOLD`). 없으면 빈 배열(DSH-003). 메시지는 원인+해결 방법 한국어.

## 처음 사용 안내 판정(DSH-004, `onboarding_step`)

`connection nil → 1` · `tone_summary.state == "never"(learning_state nil) → 2` · `!BotSetting.current.bot_on?(= !enabled?) → 3` · 아니면 nil(상자 숨김).

## 3-S 통합 참고

- **뷰·쿼리의 댓글함 링크는 리터럴 경로**: `/comment_inbox?status={unprocessed|posted|pending|hold|failed}&period=today`, `/comment_inbox?period=today`. F8의 `status` 파라미터 값이 이 키와 일치해야 한다(DSH-002). 라우트 연결되면 `comment_inbox_path(...)`로 바꿔도 됨(선택)
- **`bot_settings.auto_stopped_at` 열 필요**(마이그레이션 1개, 3-S 소유) — `_bot_status_card`와 WarningsQuery가 `BotSetting.current.auto_stopped_at`을 참조. 마이그레이션 적용 전 렌더 시 NoMethodError
- 봇 상태 카드의 모드 전환 버튼 없음 — F9 링크(`/bot_settings`)만
- `_connection_status_card`는 `InstagramConnectionsHelper`의 `connection_status_class/text`·`LAST_CHECK_TEXT` 상수 재사용(전역 헬퍼라 다른 컨트롤러 뷰에서도 사용 가능)
- `l(..., format: :short)` — ko.yml `time.formats.short`(`"%m-%d %H:%M"`) 사용
- 안내 상자 색은 blue(정보 안내), 경고만 red — 13.1 색채 규율

## 자체 검증

- `bin/rubocop app/controllers/dashboards_controller.rb app/queries/dashboards app/views/dashboards` — 3 files inspected, no offenses
- 전체 테스트·zeitwerk·서버 기동은 병렬 규칙상 미실행(7-P·3-S가 담당)

## Phase 6-3 수정 (2026-12-12 — F7 해당분)

- W1-①: `_bot_status_card.html.erb`에 모드 전환 버튼 2개 추가(자동/승인 — `bot_settings_path` PATCH + `bot_setting[mode]`, 봇 꺼짐·자동 정지 중에도 전환 가능). 봇 상태 라벨 주석 갱신.
- W1-②: 승인 대기 함 구역 추가 — `DashboardsController`에 `@pending_count`·`@pending_replies`(최신 5건) 로드 + `approve_all` 액션(pending 전부 `ApproveReplyService` 순회 → 성공 시 `SendRepliesJob.perform_later` 1회) + 신규 파셜 `_pending_inbox.html.erb`(건수·최신 5건·'승인하고 발송' turbo_confirm).
- W2: `onboarding_step` 2단계 조건을 `%w[never interrupted failed]`로 확대(학습 실패·중단도 학습 안내로).
- W5: '새 댓글' 카드 링크를 `/comment_inbox?period=today`(전체+오늘)로 수정 — 카드 수치와 목록 일치.
- M2: failed_accumulated 경고 path에 `period=today` 추가.
- M3: auto_stopped 경고 문구를 원인 비단정형으로 교체("봇이 자동으로 정지됐습니다 — 연결 화면에서 원인(계정 제한·토큰 오류)을 확인…", ACC-005 경유 오인 방지).
- S1: `EnableService`의 `respond_to?(:auto_stopped_at)` 가드 제거 — `update!(enabled: true, auto_stopped_at: nil)`로 단순화.
- **3-S 라우트 요청(추가)**: `post "dashboards/approve_all", to: "dashboards#approve_all", as: :dashboards_approve_all` — 뷰는 라우트 등록 전에도 렌더되도록 리터럴 경로 `/dashboards/approve_all`을 쓴다.
- **남은 테스트 불일치(오케스트레이터 조치 필요 — 테스트 파일 수정 불가)**: `test/controllers/dashboards_controller_test.rb:46` '새 댓글' 링크 단언이 W5 이전 값(`status=unprocessed&period=today`) — W5 반영으로 이 1건은 실패가 정상. W1 approve_all 테스트는 아직 없음.
- 검증: Batch D 7경로 111 runs(2 failures = 위 테스트 불일치 2건뿐) · `bin/rubocop` 0 · `bin/brakeman` 0.

## Phase 6-4 (2026-12-12 — 마무리)

- 부수 수정: `approve_all` 리다이렉트 `dashboards_path` → `root_path`(라우트에 `dashboards_path` 헬퍼가 없어 런타임 NameError — 미동작 경로였음).
- N3: `show.html.erb`의 승인 대기 함 렌더를 `@bot_setting.mode == "approval"`로 제한(9.2 '승인 대기 함(승인 모드)') — auto 모드는 구역 자체 숨김.
- N1 테스트 3건 추가: ① approve_all → pending 전부 approved_at 기록 + SendRepliesJob 1회 큐잉(posted 전환은 SendRepliesJob 몫 — RPL-007로 테스트에서 미수행) ② auto 모드 행은 스킵(pending 유지·approved_at nil) ③ auto 모드에서 구역 미렌더.
- 검증: 대시보드+재생성+댓글함 79 runs, 342 assertions, 0 failures · `bin/rubocop` 0.
