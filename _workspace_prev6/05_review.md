# 05_review.md — Batch D(4단계 F7·F8·F9) 리뷰 (2026-12-12)

**판정: CHANGES_REQUESTED** — BLOCKER 1 · CRITICAL 1 · WARNING 5 · MINOR 5 · SUGGEST 1

재검증: Batch D 6경로 테스트 재실행 `RAILS_ENV=test tmp/rt.sh bin/rails test` → 91 runs, 368 assertions, 0 failures. 차단 목록 소실은 `bin/rails runner`(테스트 환경)로 런타임 재현: mode만 제출 → `blocked_username_list ["spam_user"]→[]`, `blocked_keyword_list ["광고"]→[]`.

## 지적 목록

### BLOCKER

- **B1. 설정 부분 저장 시 차단 목록 무음 소실** — `app/controllers/bot_settings_controller.rb:46-50` (GEN-003·F9·데이터 무결성)
  `assign_form_attributes`가 `blocked_username_list=`·`blocked_keyword_list=`를 **조건 없이** 호출한다. 설정 화면은 섹션별 독립 폼(응답 모드·속도·범위·말투 가이드·AI 모델)이라 다른 섹션 저장 시 `setting_params[:blocked_usernames]`가 nil → `"".split("\n")` → `[]` → `"[]"`로 덮어써진다. 결과: 운영자가 지정한 차단 사용자·키워드가 소실되고 다음 수집부터 차단 대상 댓글에 AI 호출·자동 모드 공개 발송이 가능해진다(GEN-003 제외 판단의 입력이 무음 삭제). 런타임 재현 완료.
  **수정**: `if setting_params.key?(:blocked_usernames)` 가드로 실제 제출된 폼만 반영(또는 섹션별 update 스코프 분리) + 부분 제출 시 차단 목록 보존 회귀 테스트 추가. 현재 테스트는 전 필드 동시 제출만 커버(`test/controllers/bot_settings_controller_test.rb:76`).

### CRITICAL

- **C1. 삭제됨 행의 '다시 생성'이 항상 실패** — `app/services/reply_generations/regenerate_reply_service.rb:7` vs `app/views/comment_inboxes/_row_actions.html.erb:63-74` (PRD 8.4·9.3·F8 구현방식)
  PRD 8.4 "거절됨·삭제됨 건은 '다시 생성' 또는 '직접 작성'으로 새 답글을 만들 수 있다", 9.3·F8(v0.9) 모두 삭제됨에 다시 생성을 명시. 그러나 `REGENERABLE_STATUSES = %w[pending hold failed rejected]`에 `deleted`가 없어 버튼이 노출된 행은 전부 "다시 생성할 수 없는 상태입니다" alert로 끝난다. Batch C 서비스와 Batch D 노출 계약의 불일치.
  **수정**: 둘 중 하나 — ① 서비스에 `"deleted"` 추가(유니크 인덱스상 deleted는 비활성이라 신규 행 생성 가능, 1줄) ② 삭제됨 행에서 다시 생성 버튼 제거 + PRD 8.4·9.3 갱신. ①이 PRD 원칙에 부합.

### WARNING

- **W1. PRD 9.2 화면 구성 불일치 2건** — `app/views/dashboards/_bot_status_card.html.erb:34`·`app/views/dashboards/show.html.erb` (PRD 9.2)
  ① 9.2 봇 상태는 "모드(자동/승인/꺼짐/자동 정지)와 **전환 버튼**"을 요구하나 구현은 라벨+설정 링크뿐(F7 노트에 생략 기록). ② 9.2의 "**승인 대기 함(승인 모드)** — 대기 건수·최신 목록·'승인하고 발송' 버튼" 구역이 대시보드에 없음(지표 카드→댓글함 2클릭으로 대체됨). v0.9가 "9.2~9.4 확정"이라 명시했으므로 현행 PRD와 구현이 어긋난다.
  **수정**: 구현 추가하거나 PRD 9.2를 갱신해 위임·축소를 계약으로 확정 — 둘 중 하나는 반드시 정리.
- **W2. 학습 실패·중단 시 처음 사용 안내가 막다른 길** — `app/controllers/dashboards_controller.rb:37` (DSH-004·LRN-005)
  `@tone_summary.state == "never"`만 2단계로 보내므로 학습이 `failed`/`interrupted`인 연산자에게 3단계(봇 켜기)를 보여준다 — 켜기는 LRN-005로 막혀 이유만 보고 끝난다.
  **수정**: `%w[never interrupted failed]`를 2단계 조건에 포함.
- **W3. 계정주인 답변 + pending 답글 조합에서 탭·행 불일치** — `app/queries/comment_inboxes/inbox_query.rb:109-110·167-176` (8.5·GEN-011)
  `pending_approval` 탭은 pending 답글 존재만 보므로 owner_answered 행도 탭 건수에 포함되는데, 행 배지는 '계정주인이 답변'이고 `_row_actions`는 이 상태의 버튼을 하나도 렌더하지 않아 승인할 수 없는 행이 탭에 섞인다.
  **수정**: pending_approval 탭 조건에 owner 대댓글 NOT EXISTS를 추가하거나(탭 정의 정합), owner_answered 행에도 거절 등 최소 작업을 노출.
- **W4. 직접 작성 발송에 확인 단계 없음** — `app/views/comment_inboxes/_row_actions.html.erb:38-42·55-59·66-70` (F8 수용조건 "발송·삭제·거절에는 확인 단계가 있다"·13.3)
  '작성하고 발송'은 approve+큐잉(실제 발송으로 이어짐)인데 turbo_confirm이 없다. 승인·거절·삭제에는 있어 기준과 불일치.
  **수정**: 제출 버튼에 turbo_confirm 추가, 또는 PRD에 '직접 작성은 입력 자체가 확인' 예외를 명시.
- **W5. '새 댓글' 지표와 카드 링크 대상 불일치** — `app/queries/dashboards/today_metrics_query.rb:28` vs `app/views/dashboards/_metrics_cards.html.erb:4` (DSH-002)
  new_comments는 대댓글 포함 오늘 전체인데 링크는 `status=unprocessed&period=today`(최상위·미처리만) — 카드 숫자와 도착 목록이 다르게 보인다.
  **수정**: 링크를 `period=today`(전체)로 바꾸거나 지표·링크 기준을 하나로 맞춤.

### MINOR

- **M1.** `app/controllers/dashboards_controller.rb:21` — today_comments에 `.by_kind("visitor")` 미적용. F7 계약("최상위 방문자 댓글") 대비 계정주인 최상위 댓글이 섞일 수 있음.
- **M2.** `app/queries/dashboards/warnings_query.rb:47` — failed_accumulated 링크에 `period=today` 누락. 메시지는 '오늘 N건'인데 목록은 전체 기간 실패.
- **M3.** `app/queries/dashboards/warnings_query.rb:28-31` — auto_stopped 경고 문구가 원인을 '계정 제한'으로 단정. ACC-005 연결 끊김 경유의 `stop!`도 같은 열을 기록하므로 연결 오류 경고와 동시 표시될 때 오인 소지. "봇이 자동 정지되었습니다"로 원인 비단정 권장.
- **M4.** `app/controllers/comment_inboxes_controller.rb:26` — 게시글 필터 드롭다운 상한 100건, 초과분은 선택 불가·안내 없음.
- **M5.** `app/queries/dashboards/today_metrics_query.rb:48` — failed_today가 updated_at 대체(주석 명시됨). 상태 전이 외 갱신도 오늘 실패로 셀 수 있어 실패 마감 시각 열 검토 여지.

### SUGGEST

- **S1.** `app/services/bot_settings/enable_service.rb:21` — `respond_to?(:auto_stopped_at)` 가드는 마이그레이션 결선 후 상시 참. 다음 파형에서 제거해도 됨.

## 1-hop 확인 내역

- SEC-001: 신규 컨트롤러 3개 전부 `ApplicationController` 기본 로그인 요구 상속, `skip_before_action` 없음. 행 작업·enable·disable 전부 POST(`/comment_inbox/:id/*`, member `enable·disable`). update permit에 `enabled` 없음 → 테스트로도 검증(`bot_settings_controller_test.rb:126`).
- 시그니처: `Approve/Revise/Reject/CreateManual/DeletePosted` 서비스 키워드 인자와 F8 호출부 전부 일치. `RegenerateReplyService.new.call(reply:)`·`RegenerationResult(success/reason)` 일치. `ReplyDeliveries::Result.ok?/message` 일치. `SendRepliesJob.perform` 무인자 — `perform_later` 호출 양쪽(승인·직접 작성·retry_send) 일치.
- 서비스 재검증: 승인은 status pending + mode approval 재확인(RPL-001), URL 가드는 발송 직전 재검사 존재(`deliver_reply_service.rb:102-107`), GEN-011은 활성 부분 유니크 인덱스 + 서비스 이중 방어.
- stop! 단일 결선: `enabled` 쓰기가 stop!·Enable·Disable 3곳뿐 — 자동 정지는 전부 stop! 경유로 auto_stopped_at 기록(RPL-010·11.1), Disable은 보존, Enable은 해제(테스트 확인).
- 상태 매핑: 탭 7종=F8 v0.9 계약과 일치(unprocessed=답글·skip·owner 답변 무), 행 우선순위(owner>답글>skip>미처리) 테스트 존재. 12.5 색+텍스트 병기 확인.
- DSH: 오늘 집계 전부 `Time.zone`/`Time.current`(Seoul, DSH-001). 경고 6종 판정 로직이 실제 상태 판정자(computed_status·paused?(at: 키워드)·auto_stopped_at·configured?)와 일치. 없으면 빈 배열(DSH-003). 지표 카드→댓글함 링크 5종 파라미터가 TABS와 일치(DSH-002, pending→pending_approval 3-S 수정 확인).
- 쿼리: N+1 없음(comments includes post, replies 1회 그룹핑, owner pluck 1회). LIKE `sanitize_sql_like` 적용. 페이지네이션 50건 offset+has_next. 쿼리 객체는 filters/now 키워드만 수신(params·Current 미수신). raw SQL은 정적 문자열만.
- 컨벤션: `app/services/bot_settings.rb` 네임스페이스 파일 존재, 뷰에서 쿼리 없음, Turbo 422/303 준수, 마이그레이션은 열 추가 전용, `paused?(at:)` 등 키워드 전용 호출부 전부 키워드 사용(2단계 교훈 준수).

## 검증하지 않은 것

- 시스템 테스트(브라우저 E2E) 미존재 — Turbo confirm 동작은 통합 테스트 레벨로만 확인.
- 외부 API 실호출 금지 원칙에 따라 Instagram·Z.ai 실동작 미검증(스텁 테스트만).
- 전체 게이트(607 runs·RuboCop·Brakeman·zeitwerk)는 오케스트레이터 실행 결과를 인용 — 본 리뷰는 Batch D 6경로 91건만 재실행.
- `Date#beginning_of_day`의 zone 동작(Rails 8.1 기본 `to_time_preserves_timezone`)은 소스 상 `Time.zone` 의존으로 판단, 런타임 cross-check 생략.

---

## 재리뷰(1차 루프) — 2026-12-12 (Phase 6-3 수정분)

**판정: CHANGES_REQUESTED** — BLOCKER 0 · CRITICAL 1(신규 N1) · WARNING 0 · MINOR 3 · SUGGEST 1

기존 지적 중 B1·C1·W1①·W2·W3·W4·W5·M2·M3·S1 해소 확인. W1②는 구현됐으나 라우트 누락으로 동작하지 않는다(신규 N1). M1·M4·M5는 이번 수정 범위 밖(다음 파형 과제로 유지).

### 절별 해소 확인

- **B1(GEN-003) — 해소.** `bot_settings_controller.rb:49-54` — `setting_params.key?(:blocked_usernames)`·`key?(:blocked_keywords)` 가드로 실제 제출된 폼만 반영. 회귀 테스트 2건(`test/controllers/bot_settings_controller_test.rb:102` 모드만 PATCH → 차단 목록 유지, `:116` 차단 포함 PATCH → 정규화 갱신)이 실동작을 고정. 새 대시보드 모드 전환 버튼이 보내는 mode 단독 PATCH 경로도 이 가드가 보호한다.
- **C1(PRD 8.4·9.3) — 해소.** `REGENERABLE_STATUSES`에 `"deleted"` 추가(`regenerate_reply_service.rb:8`). 정적 검증: 부분 유니크 인덱스 `status IN ('pending','posting','posted')`(db/schema.rb:162)와 `scope :active`가 deleted를 제외하므로 삭제됨 행 재생성은 새 pending 행을 만들 수 있다. pending 대상은 `mark_hold!` 마감 뒤 생성(GEN-011 — 테스트 `regenerate_reply_service_test.rb:70`), RecordNotUnique 경합도 실패 반환(`:139`). T-INBOX 스코프 테스트 통과(아래 회귀). [MINOR N4] deleted 상태 자체의 회귀 테스트는 없다(failed·rejected와 동형이라 정적 검증으로 대체 가능).
- **W1(PRD 9.2) — ① 해소, ② 미완료(신규 N1).** ① 모드 전환 버튼 2개(자동·승인 — `_bot_status_card.html.erb:35-44`, PATCH `bot_settings` + `bot_setting[mode]`)·현재 모드 표시. ② 승인 대기 함 구역(건수·최신 5건·'승인하고 발송' turbo_confirm — `_pending_inbox.html.erb`)과 `approve_all` 액션(`dashboards_controller.rb:23-34`)을 구현했으나 **`post "dashboards/approve_all"` 라우트가 config/routes.rb에 없다**(F7 6-3 문서의 3-S 라우트 요청이 미반영). 테스트 환경 라우트 표에서 `POST /dashboards/approve_all` 부재 확인 — 버튼 클릭이 항상 RoutingError(404). 액션 자체는 준수: `status: "pending"`만 조회, `ApproveReplyService`가 pending + approval 모드를 재확인(RPL-001·002 — auto 모드 과도 pending은 스킵), 무인자 호출로 임의 상태를 건드리지 않는다.
- **W2(DSH-004) — 해소.** `onboarding_step` 2단계 조건을 `%w[never interrupted failed]`로 확대(`dashboards_controller.rb:56`). 2단계 링크 `/instagram_connection`은 학습 카드를 렌더하고 그 카드에 '다시 학습' 버튼이 실재한다(`tone_learnings/_card.html.erb:72`) — failed도 실제 재학습 동선이 있다.
- **W3(8.5) — 해소.** pending_approval 탭에 계정주인 대댓글 NOT EXISTS 추가(`inbox_query.rb:110-117`, 문자열 보간 없는 heredoc — Brakeman 0 유지). 전체 탭 행은 display_status 우선순위(owner > 답글)로 '계정주인이 답변' 배지 유지(`_row.html.erb`).
- **W4(F8 수용조건) — 해소.** '작성하고 발송' 제출 3곳(`_row_actions.html.erb:41·58·69`) 전부 turbo_confirm.
- **W5(DSH-002) — 해소.** '새 댓글' 카드 링크를 `/comment_inbox?period=today`로 수정(`_metrics_cards.html.erb`) — new_comments(오늘 전체) 기준과 일치.
- **M 반영 — 해소.** M2 failed_accumulated path에 `period=today`(warnings_query.rb:48). M3 auto_stopped 문구 비단정형("원인(계정 제한·토큰 오류)을 확인", :31). S1 EnableService 가드 제거 — `update!(enabled: true, auto_stopped_at: nil)` 단순화, 마이그레이션 20261212101507 적용·schema 반영 확인.

### 신규 발견

- **N1. [CRITICAL] '승인하고 발송' 버튼이 라우트 미등록으로 항상 404** — `config/routes.rb`(전체) vs `app/views/dashboards/_pending_inbox.html.erb:10` (PRD 9.2 · W1-② 후속)
  `button_to "승인하고 발송", "/dashboards/approve_all", method: :post`에 매칭되는 라우트가 없다(테스트 환경 라우트 표 확인). approve_all 테스트도 없어 통합 테스트가 잡지 못했다. W1-②의 핵심 동작(운영자 전체 승인 → 발송 큐잉)이 화면에서 불가하다. 렌더는 라우트 없이도 통과하므로 기존 테스트는 녹색으로 남는다.
  **수정**: `config/routes.rb`에 `post "dashboards/approve_all", to: "dashboards#approve_all"` 추가(1줄) + 컨트롤러 테스트 1건(pending 1건 이상 승인 시 리다이렉트·notice, pending만 승인, 모드 불일치 행 스킵 — `dashboards_controller_test.rb`).
- **N2. [MINOR] approve_all·승인 대기 함에 테스트 부재** — N1과 동일 원인. pending-only 조회·RPL-001(모드 불일치 스킵)·0건 alert 동작이 무보호다.
- **N3. [MINOR] 승인 대기 함이 모드와 무관하게 표시** — `_pending_inbox`는 auto 모드에서도 렌더되고 `@pending_count`는 mode=auto의 과도 pending(발송 잡 대기 행)도 센다(dashboards_controller.rb:16). auto 모드에서 버튼을 누르면 0건 승인 → "승인할 답글이 없습니다" alert로 숫자와 결과가 어긋난다. 안전 문제는 없으나 PRD 9.2는 이 구역을 '승인 모드'로 규정 — approval 모드일 때만 버튼 노출(또는 카운트를 mode=approval로 한정) 권장.
- **N4. [MINOR] deleted 재생성 회귀 테스트 없음** — C1 수정분. `regenerate_reply_service_test.rb`에 deleted 케이스 1개(failed·rejected 테스트와 동형) 추가 권장.
- **N5. [SUGGEST] SendRepliesJob 중복 큐잉** — approve_all은 ApproveReplyService 내부 큐잉(건당)과 컨트롤러 큐잉 1회가 겹친다. 잡이 approved pending을 멱등 픽업하므로 해로움은 없으나 컨트롤러 쪽 큐잉(`dashboards_controller.rb:27`)은 제거해도 된다.

### 회귀 확인

- 계약 변경 갱신 3건 확인(오케스트레이터 — 테스트 재작성 리뷰 앞 규칙 준수): 대시보드 링크 단언 2건(`dashboards_controller_test.rb:48·56` — W5 새 계약값, 카드→필터 연결이라는 단언 의미 유지), warnings path 단언 1건(`warnings_query_test.rb:110` — period=today).
- 스코프 재실행: `RAILS_ENV=test tmp/rt.sh bin/rails test` 7경로 — **111 runs, 455 assertions, 0 failures, 0 errors, 0 skips**. 전체 게이트(609 runs 0 failures·RuboCop 0·Brakeman 0)는 오케스트레이터 실행 결과 인용.
- 1-hop: routes.rb 전체 재독 · `_bot_status_card` · `_pending_inbox` · `_row_actions` · `_row` · `regenerate_reply_service` · `approve_reply_service` · `enable_service` · `inbox_query` · `send_replies_job` · B1 테스트 2건 · schema 부분 유니크 인덱스. 신규 액션(approve_all)도 ApplicationController 기본 로그인 요구를 상속(SEC-001).

### 최종 판정

**CHANGES_REQUESTED** — 기존 12건 중 10건 해소(잔여 M1·M4·M5는 이번 범위 밖). 신규 CRITICAL 1건(N1 라우트 누락)만 남는다. 수정은 routes.rb 1줄 + 테스트 1건이다. N1 해소를 확인하면 BLOCKER·CRITICAL 0으로 APPROVED한다.

---

## 최종 재리뷰(6-4 확인 라운드) — 2026-12-12

**판정: CHANGES_REQUESTED** — N1·N3·N4·부수 수정은 전부 해소. 단, 이번 라운드 지정 검증 명령(`bin/rails test test/controllers/dashboards_controller_test.rb` 단독 실행)이 **시드 불문 2건 실패로 결정적(red)** — 유일한 잔여 지적 R1(테스트 인프라). 비즈니스 코드·전체 게이트는 문제 없음(613 runs 2672 assertions 0 failures — 오케스트레이터 주장치를 본 리뷰가 직접 재현해 확인, RuboCop·Brakeman 게이트도 이전 결과 인용 유효).

### 6-4 수정 검증

- **N1 해소.** `config/routes.rb:19` `post "dashboards/approve_all", to: "dashboards#approve_all", as: :dashboards_approve_all` — 테스트 환경 라우트 표에서 `POST /dashboards/approve_all` 실재 확인. 신규 테스트 3건이 실동작을 고정: ① 승인 모드 pending 2건 approve_all → `approved_at` 기록·상태는 pending 유지(posted 전환은 잡 몫 — RPL-007)·`assert_enqueued_with(SendRepliesJob)`·root_path 리다이렉트(`dashboards_controller_test.rb:149`) ② auto 모드 행은 pending·approved_at nil 유지(모드 불일치 스킵 — RPL-001, `:170`) ③ auto 모드에서 '승인 대기 함' 미렌더(N3 회귀, `:188`).
- **N3 해소.** `_pending_inbox` 렌더를 `@bot_setting.mode == "approval"`일 때만(`show.html.erb:30-31`) — PRD 9.2 "승인 대기 함(승인 모드)"와 일치. 지표 카드의 '승인 대기' 링크는 모드 무관 유지(DSH-002 내비, 문구가 '함' 없어 미렌더 단언과 무충돌).
- **N4 해소.** deleted 재생성 회귀 테스트(`regenerate_reply_service_test.rb:70`) — 새 pending 행 생성·이전 행 deleted 유지·유니크 인덱스 비충돌을 단언.
- **부수 수정 해소.** `approve_all` 리다이렉트를 `root_path`로(`dashboards_controller.rb:30·32`) — dashboards 헬퍼는 라우트 표에 없어(roots는 `GET /`뿐) 기존 `dashboards_path`는 NameError였다. 올바른 결선.

### 잔여 지적

- **R1. [WARNING — 승인 조건으로 남김] 파일 단독 실행이 결정적으로 실패(SEC-003 rate_limit 누적)** — `test/controllers/dashboards_controller_test.rb` + `test/test_helper.rb:30` (6-4 테스트 추가가 임계를 넘김)
  원인(런타임 재현 완료): `log_in_as`가 실제 로그인 POST(SEC-003 `rate_limit to: 10, within: 3.minutes`)이고, 이 파일의 setup이 `travel_to NOW`(고정 시각)라 3분 창이 만료되지 않아 프로세스당 카운터가 누적된다. 이 파일은 로그인 POST 12회(6-4 전 9회)라 11·12번째 로그인이 429 → 해당 테스트는 세션 없이 로그인 화면 리다이렉트·빈 본문으로 실패. 실행 순서(시드)에 따라 신규·기존 어느 테스트든 실패 주체가 바뀐다(관찰: :68·:170·:149 등). 파일이 13건이라 병렬화 임계(50) 미만 → 항상 단일 프로세스로 돌므로 단독 실행은 100% 실패. 전체 스위트는 8워커에 로그인이 분산돼 통과한다(위 613 재현).
  **수정(1줄 권장)**: `test_helper.rb`의 `IntegrationTest` setup(또는 이 파일 setup/teardown)에 `Rails.cache.clear` 추가 — rate_limit 카운터의 테스트 간 누적을 제거한다. 테스트 내부(1회 로그인) 카운팅은 유지되므로 sessions_controller_test의 429 시나리오에는 영향 없다. 대안: 이 파일의 `travel_to NOW` 창을 로그인마다 흐르게 하거나 로그인 POST 통수를 줄이는 방법도 가능하나 cache clear가 가장 작다.

### 최종 판정

**CHANGES_REQUESTED** — N1 라우트·테스트 3건·N3·N4·부수 수정 전부 해소(기존 재리뷰 조건 "N1 해소 시 APPROVED"의 전제는 충족). 그러나 이번 라운드 승인 근거로 지정된 스코프 검증 명령이 결정적으로 실패하는 상태에서 승인할 수 없다(품질 게이트 "테스트 통과" — 파일 단독 실행 기준). R1 수정(`Rails.cache.clear` 1줄) 후 스코프 재실행이 녹색이면 **BLOCKER 0 · CRITICAL 0 · WARNING 1(R1 해소 후 0)** 로 APPROVED한다. 재검토 범위: dashboards_controller_test 단독 실행 녹색 확인만이면 충분하다.

---

## 최종 확인(2회차) — 2026-12-12

**판정: APPROVED** — BLOCKER 0 · CRITICAL 0 (잔여 WARNING 0 · 신규 MINOR 1·다음 배치 과제)

### 확인 결과(요청 범위 4점 + 승인 조건)

- **N1 라우트** — `config/routes.rb:19` 재확인(변경 없음). 테스트 환경 라우트 표에서 `POST /dashboards/approve_all → dashboards#approve_all` 실재는 전 라운드 확인 완료.
- **R1 수정 — test_helper.rb**: `IntegrationTest#setup`에 `super; Rails.cache.clear` 추가(SEC-003 카운터의 테스트 간 누적 제거 — travel_to 고정 창의 429 원인 차단). **dashboards_controller_test.rb setup**에 `super` 1줄 추가로 IntegrationTest setup이 실적용되게 결선(누락 시 cache clear가 무효였던 2차 원인 제거).
- **스코프 재실행**: `RAILS_ENV=test tmp/rt.sh bin/rails test test/controllers/dashboards_controller_test.rb` — **기본 시드·777 2회 모두 13 runs, 0 failures** (R1 해소). 신규 테스트 3건(:150 approve_all 승인 기록·큐잉, :171 auto 모드 행 스킵, :185 자동 모드 승인 대기 함 미렌더) 변동 없음 재확인.
- **SEC-003 회귀 없음**: `sessions_controller_test.rb` — 12 runs, 0 failures. 429(로그인 시도 제한) 검증은 테스트 안에서 자체적으로 유지된다(setup의 cache clear는 테스트 간 누적만 제거).
- **전체 게이트**: 613 runs 2672 assertions — 4회 실행 중 3회 0 failures. 1회 실패는 아래 MINOR(이번 배치 변경분과 무관).

### 신규 발견(다음 배치 과제 — 승인에 영향 없음)

- **M6. [MINOR] 전체 스위트 간헐 실패 — revise_text! 이력 타임스탬프 1ms 경합** — `test/models/instagram_reply_test.rb:164-175` (Batch C 테스트, 이번 배치 범위 밖)
  두 번째 `revise_text!("두 번째 수정")`이 내부 `Time.current`로 기록하고 단언은 `reply.updated_at.iso8601(3)`을 별도 시점에 읽어 밀리초 경계를 사이에 두면 1ms 어긋남(관찰: 613 runs 4회 중 1회 `.639` vs `.640`). 기존 커밋 559d422가 같은 유형(GEN-002 나노초 의존)을 정리한 전례가 있다. **수정 제안**: 두 번째 수정에 `at:`을 주고 고정 시각으로 단언하거나 `travel_to`로 감싼다.

### 최종 판정

**APPROVED** — 재리뷰(1차 루프)의 조건("N1 해소 시 APPROVED")과 최종 확인(6-4 라운드)의 승인 조건("R1 수정 후 스코프 재실행 녹색")이 모두 충족됐다. Batch D(4단계 F7·F8·F9 + 6-3·6-4 수정)를 승인한다. 잔여 과제: M1·M4·M5·M6(MINOR — 다음 배치), N5(SUGGEST).
