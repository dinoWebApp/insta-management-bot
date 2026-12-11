# 05_review.md — Batch B(2단계: 말투 학습 F3 + 댓글 수집 F4) 코드 리뷰 (2026-12-11)

- 검증: `tmp/rt.sh bin/rails test` → 364 runs · 1,756 assertions · 0 failures / `bin/rubocop` → 112 files, 0 offenses / `bin/brakeman` → 0 warnings
- 범위: 작업 트리 전체(모델 5 · 수집 도메인 7 · 학습 도메인 5 · 화면 8 · 마이그레이션 5 · 테스트 20+)와 1-hop 호출부(`InstagramConnection`·`Instagram::Client`·`ZAi::Client`·오류 계층)
- 판정: **CHANGES_REQUESTED** (BLOCKER 0 / MAJOR 2 / MINOR 5 / SUGGEST 3)

## BLOCKER (0건)

없음. 안전 규칙(SEC-004·ACC-005·RPL-010) 경로는 1-hop까지 직접 확인해 통과했다.

- SEC-004: `paging.next` URL은 어디서도 호출·저장·로그하지 않고 `paging.cursors.after` 값만 쓴다(`scan_post_service.rb:107-112`, `sync_posts_service.rb:32-35`). `scan_cursor` 열에는 커서 값만 저장된다. 오류 메시지는 본문 전문·토큰을 넣지 않는다(`instagram.rb:84-88`, `instagram/client.rb:204-206`, `z_ai.rb:24-25`). 통합 테스트가 화면·로그 양쪽에서 가짜 토큰 표식 부재를 단언한다(`tone_learning_flow_test.rb:259-269`, `learn_tone_job_test.rb:250-270`).
- ACC-005·RPL-010: `mark_broken!` → `recompute_status!` → `BotSetting.stop!` 한 결선 유지. 수집 시작 가드가 `computed_status == "error"` 연결로 API를 부르지 않고(`run_cycle_service.rb:62`), 조회 중 368·190 오류는 재시도 없이 봇을 멈춘다(`comment_collections.rb:41-62`). ACC-007(주기 시작 뒤 토큰 교체)도 `token_issued_at` 비교로 방어한다.
- LearnToneJob 재시도 순서: `Instagram::TransientError`와 `Instagram::ApiError`는 형제 클래스라 1번째 rescue(`Instagram::ApiError`)가 재시도 대상을 삼키지 않는다(`learn_tone_job.rb:39-52`, `instagram.rb:117-120`). 재시도 상한(attempts: 2 = 1회 재시도)과 마감 콜백은 GEN-010·GEN-012·PRD 10.3과 일치하고 테스트로 고정돼 있다.
- SEC-005: AI 요청 본문은 마스킹 후 잘라낸다(`generate_profile_service.rb:56-64` — 치환을 먼저 하므로 500자 경계에서 아이디 앞부분이 새는 일이 없다). 작성자 아이디·user_id는 요청 어디에도 없다. 테스트가 `@fan1`·계정주인 아이디 부재를 단언한다.

## MAJOR (2건) — 고쳐야 함

### M1. 대댓글 페이지 상한 넘은 대댓글이 '삭제된 댓글'로 잘못 표시된다 — LRN-001 · PRD 11.2

- 위치: `app/services/comment_collections/scan_post_service.rb:206-210`(`mark_missing_comments_deleted`), 상한 정의 `app/services/comment_collections.rb:11-12`, 이어 보기 `scan_post_service.rb:76-95`
- 문제: 새로고침 조회가 "completed"로 끝나면 `last_seen_at < scan_started_at`인 **모든** 행을 `deleted_on_instagram = true`로 바꾼다. 그러나 대댓글 이어 보기는 조회 1회당 10페이지·댓글당 5페이지에서 조용히 멈춘다(예외 아님 — PRD 설계). 상한 넘은 대댓글은 "조회하지 못한" 것일 뿐 "사라진 것으로 확인된" 것이 아니다. 새 대댓글이 계속 달리는 인기 게시글에서는 오래된 대댓글이 구조적으로 상한 밖으로 밀려나므로, 주기마다 **실제로 살아 있는 계정주인 대댓글이 영구 삭제 플래그로 바뀐다.** `ToneExamples` 재구성이 `deleted_on_instagram = false` 행만 뽑으므로(`build_examples_service.rb:45-54`) 해당 대댓글은 말투 학습에서 빠지고 되돌아오지 않는다(LRN-001 학습 데이터 손실). PRD 11.2의 `deleted_on_instagram` 정의("새로고침 조회에서 사라진 것으로 확인된 댓글")와도 어긋난다.
- 수정 제안: 삭제 표시를 "이번 조회가 실제로 다 본 범위"로 한정한다. (a) 조회 중 본 댓글 ID를 모으고, 대댓글 이어 보기가 잘린 부모(`@reply_pages` 상한 도달·대댓글 커서 남음)의 미확인 대댓글은 표시에서 제외하거나, (b) 상한에 닿아 끝난 조회는 "completed" 대신 별도 outcome(예: "completed_with_reply_gap")으로 끝내 삭제 표시를 건너뛴다. 회귀 테스트: 상한(10페이지)을 넘는 대댓글이 있을 때 completed에서 미확인 대댓글 행이 `deleted_on_instagram`이 유지되는지 단언(현재 테스트는 최상위 댓글 1건 케이스만 있다 — `scan_post_service_test.rb:236-247`).

### M2. 말투 학습이 수집 잠금과 무관하게 돌아 수집 주기와 동시 실행될 수 있다 — COL-002·COL-009 · PRD 10.3·11.2

- 위치: `app/jobs/learn_tone_job.rb:13-38`, `app/services/comment_collections/sync_recent_posts_service.rb:19-49`(잠금 없음), 경합 지점 `app/services/comment_collections/scan_post_service.rb:145-171`(`find_by` → `create!`), 영향 `app/services/comment_collections/run_cycle_service.rb:49-51`
- 문제: `CollectCommentsJob`은 매분(설정 주기 1~15분) 잠금을 잡고 돌지만, 학습(`LearnToneJob` — 연결 직후·주 1회·수동)은 `CollectionState.acquire_lock!`을 거치지 않는다. 학습은 30개 게시글 × 게시글당 최대 50페이지 + 대댓글 이어 보기 + Z.ai 호출로 수 분이 걸릴 수 있어 수집 주기와 겹치는 것이 예외가 아니다. 같은 게시글을 두 실행이 동시에 스캔하면 같은 `instagram_comment_id`에 대해 양쪽 다 `find_by`가 nil을 돌려주고 한쪽 `create!`가 `ActiveRecord::RecordNotUnique`로 떨어진다. 유니크 인덱스가 중복 행은 막지만(COL-002는 지켜진다) 그 예외는 (a) 학습에서는 `rescue StandardError`에 걸려 실패 코드 "error"로 전체 학습이 끝나고, (b) 수집 주기에서는 `fail_cycle`로 연속 실패 수를 올려 COL-009의 15분 멈춤을 오염시킨다(원인은 로컬 경합인데 `connection_error` 사유로 기록). 같은 게시글 행의 `scan_cursor`·`scan_started_at`·`scanned_at` 동시 갱신도 last-write-wins로 어긋날 수 있다.
- 수정 제안: 1) 경합 지점을 멱등하게 — `save_comment`에서 `ActiveRecord::RecordNotUnique`를 rescue해 `find_by`로 재조회해 갱신 경로로 보낸다(유니크 인덱스가 이미 있으니 최소 수정이다). 2) 학습 진입점(`SyncRecentPostsService`)도 같은 잠금을 획득해 진행하고 끝나면 놓는다(3분 takeover 규약 준용). 3) 회귀 테스트: 같은 댓글을 두 스캐너가 저장할 때 행 1개·양쪽 정상 종료를 단언.

## MINOR (5건)

1. **잠금 해제가 takeover된 주기의 잠금을 지울 수 있다** — `app/models/collection_state.rb:42-44` + `app/services/comment_collections/run_cycle_service.rb:53-55`. 3분 takeover(규약상 설계 동작)으로 새 주기가 잠금을 가져간 뒤, 늦게 끝난 옛 주기의 `ensure`가 새 주기의 잠금을 무조건 지운다 → 다음 틱이 또 시작해 두 주기가 겹친다. `release_lock!`을 `where(locked_at: 내가 찍은 시각).update_all(locked_at: nil) == 1` 조건부 UPDATE로 바꾸면 자기 잠금만 놓는다.
2. **`comments_count`가 응답에 없으면 그 게시글이 매 주기 변경 조회 대상이 된다** — `app/models/instagram_post.rb:34-37`. `change_scan_due?(api_count: nil)`은 `comments_count != nil`이 항상 참이어서 완료 후에도 매 주기 다시 조회한다(COL-007 위반 여지). `api_count.present? && comments_count != api_count.to_i`로 바꿔 값 모름은 새로고침 판단에 맡긴다.
3. **대댓글 `commented_at`이 없으면 학습 전체가 "error"로 실패한다** — `app/services/tone_learnings/build_examples_service.rb:41-72`. `pair_rows`가 `commented_at`이 nil인 행을 걸러내지 않아 `insert_all!`의 NOT NULL 제약(`replied_at`)이 터지면 트랜잭션 전체가 롤백되고 학습 실패 사유는 분류 밖 "error"가 된다. `replies` 쿼리에 `.where.not(commented_at: nil)`을 추가해 그 쌍만 건너뛴다.
4. **학습 중복 실행 가드가 check-then-act라 원자적이지 않다** — `app/jobs/learn_tone_job.rb:15-20`. 두 트리거(주기 작업+수동 클릭)가 같은 순간 가드를 통과하면 둘 다 Z.ai를 호출한다(예시 재구성은 트랜잭션으로 안전). `learning_state`를 조건부 UPDATE(`update_all("learning_state = 'running' ... WHERE learning_state IS NULL OR ...")`)로 바꿔 선점을 원자화하면 닫힌다.
5. **연결이 '오류'여도 학습이 한 번의 실패할 API 호출을 한다** — `app/jobs/learn_tone_job.rb:22-28`. `connection.nil?`만 보고 있어 `computed_status == "error"` 연결로 media_list를 호출한 뒤 `ConnectionBroken`으로 실패한다(동작은 올바르고 `mark_broken!` 재기록도 멱등). `RunCycleService` 시작 가드처럼 오류 연결이면 호출 없이 `connection_broken`으로 끝내면 호출 한도를 아끼고 사유도 즉시 나온다.

## SUGGEST (3건) — 다음 단계에서 고려

1. **숨김(hidden) 댓글을 학습 쌍에서 뺄지 정한다** — `app/services/tone_learnings/build_examples_service.rb:44-54`. 스팸·어뷰즈로 숨겨진 댓글에 단 계정주인 답글이 말투 예시가 된다. PRD가 학습에 대해서는 명시하지 않았으므로 3단계 GEN-003(숨김 제외)과 방향을 맞출지 제품 판단이 필요하다.
2. **학습 동기화에 주기당 총 페이지 예산이 없다** — `app/services/comment_collections/sync_recent_posts_service.rb:38-43`. 게시글당 50페이지 × 30개라 대형 계정 첫 학습이 호출 한도(COL-004)에 닿으면 학습은 `collection_paused`로 실패하고 자동 재개되지 않는다. 예산 상한 + 커서 이어 하기를 3단계 전에 논의할 가치가 있다.
3. **'수집한 댓글' 수가 삭제 표시 행을 포함한다** — `app/queries/comment_collections/status_query.rb:71-76`. `deleted_on_instagram = true`인 행도 센다. PRD 9.5의 "수집한 댓글 수" 정의가 모호해 4단계 대시보드가 같은 조회를 가져가기 전에 기준을 정하면 좋다.

## 잘 되어 있는 점

1. **SEC-004가 전 경로에서 일관되게 지켜진다** — 커서 값만 저장, 오류 메시지에서 본문·토큰 제거, 화면·로그 양쪽을 단언하는 테스트(`NEXT_URL_TOKEN_MARKER` 표식)까지 갖췄다.
2. **오류 분류·재시도 상한이 PRD 10장과 정확히 대응한다** — Instagram/Z.ai 오류 계층과 `cycle_wide_error?` 공동 대응, 수집 무재시도(COL-004·009가 상한), 학습 30초 1회 재시도(GEN-010·012), rescue 순서 결함을 테스트로 재발 방지했다.
3. **LRN-002·COL-002 데이터 계약이 명시적으로 보호된다** — 기존 댓글 행은 본문·좋아요·숨김·last_seen_at만 갱신(작성자 구분·봇 켜짐·created_at 불변)을 서비스 주석과 전용 테스트(`scan_post_service_test.rb:71-93`)로 고정했고, 유니크 인덱스 + `find_by` 선조회로 중복을 막는다.
4. **커서 상태 기계가 PRD F4와 정합적이다** — 커서가 남으면 `change_scan_due?`가 false가 되어 이어 보기가 항상 새로고침 모드로 이어지고(변경 조회 재개의 오정지 차단), 여러 주기에 걸친 새로고침 완료 시 `comments_count`를 비워 변경 조회 1회를 유도하는 설계가 사양 그대로다.
5. **도메인 경계와 화면 규약 준수** — 학습이 수집의 공개 진입점(`SyncRecentPostsService`)만 호출, 뷰는 로컬 변수만 사용, Query로 화면 재료 조립, 상태 배지는 색+텍스트 병행(12.5), 조치 필요 상태에만 안내 상자(DSH-003), `button_to`·303 리다이렉트·로그인 가드(SEC-001)까지 테스트로 검증했다.

## 테스트 커버리지 구멍

1. **대댓글 상한 → 삭제 표시 상호작용**(M1) — 상한을 넘는 대댓글이 있을 때 completed 조회가 미확인 대댓글을 삭제 표시하지 않는지 단언하는 테스트가 없다. 최우선.
2. **학습·수집 동시 실행**(M2) — 같은 댓글을 두 실행이 저장하는 경합에서 행 1개·양쪽 생존을 보이는 테스트가 없다.
3. **변경 조회가 상한(capped)으로 끝난 뒤의 재개 흐름** — capped 변경 조회 → 다음 주기 새로고침 이어 보기 → 완료 후 `comments_count` 비움 → 변경 조회 1회의 전체 흐름을 고정하는 테스트가 없다(현재 capped는 새로고침 모드만 테스트).
4. **`comments_count` 누락 응답 경계**(MINOR 2) — `api_comments_count: nil`인 항목의 모드 판정 테스트 없음.
5. **수동 학습 연타(동시 2회 큐잉)** — 컨트롤러는 큐잉만 하고 잡 가드가 걸러내는 것까지는 통합 레벨에서 미검증(잡 단위 가드 테스트는 있다).

---

## 재리뷰(1회차 수정분, 2026-12-11)

- 검증: `tmp/rt.sh bin/rails test` → **377 runs · 1,807 assertions · 0 failures** / `bin/rubocop` → 112 files, 0 offenses / `bin/brakeman` → 0 warnings
- 대상: `parallel/R-FIX/06_fix.md` 기재 수정분(MAJOR 2 · MINOR 5 · 커버리지 구멍 3)과 수정으로 인한 회귀 여부
- 판정: **APPROVED** (BLOCKER 0 / MAJOR 0 / MINOR 1 — 신규 1건, 비차단 / SUGGEST 0)

### 절별 해결 여부

**M1(대댓글 상한 → 오타 삭제 표시) — 해결.** `reconcile_threads`가 스레드(최상위 댓글) 단위로 판정하고 `fetch_thread_replies`가 true(끝까지 봄)일 때만 `mark_unseen_replies_deleted`(그 스레드의 `last_seen_at < @now`)를 돌린다(`scan_post_service.rb:76-109`). 시나리오별 검증:
- 묶음만으로 끝난 스레드 — `paging.blank?` = 묶음 완결(API 계약상 `paging.next` 부재는 전체임)이라 표시가 옳다.
- 이어 보기로 끝까지 본 스레드 — `cursor.blank?` → 표시 옳다. 댓당 5페이지·주기 10페이지 상한에 걸리면 커서가 남아 false → 표시하지 않는다(1회차 결함 제거).
- 여러 주기에 걸친 새로고침 — 재조회된 페이지의 스레드만 그 주기의 `@now`로 판정하고, 최종 `mark_missing_comments_deleted`는 사라진 최상위 댓글과 그 대댓글만 다룬다(`scan_post_service.rb:235-242`). 살아 있는 스레드의 대댓글은 마지막으로 본 주기의 `last_seen_at`이 유지되어 걸리지 않는다. 도중에 부모가 삭제된 경우는 부모와 마찬가지로 다음 새로고침에서 함께 표시된다(자기 치유).
- 변경 조회 멈춤 페이지 — 재조정 호출 자체가 없어 표시 없음(테스트 `scan_post_service_test.rb:264`로 고정). 조회 실패 시 표시 경로가 아예 없다.
- 잔여: 상한 밖 대댓글은 "삭제 확인"이 늦거나 영구 미표시일 수 있으나 PRD가 상한 밖 대댓글을 수집 범위 밖으로 정하므로 보수적 미탐으로 허용 범위다. 오탐(거짓 양성)은 없다.
- 테스트 4건(`scan_post_service_test.rb:156-209, 246-265`)이 각 동작을 실제로 고정한다.

**M2(학습·수집 동시 스캔) — 해결.** 두 층으로 막는다. (1) 데이터층 — `save_comment`·`upsert_post`가 `RecordNotUnique`·`RecordInvalid`를 잡아 재조회·갱신 경로로 보낸다(`scan_post_service.rb:163-169`, `sync_posts_service.rb:81-90`) — 1회차의 실해(학습 전체 실패, COL-009 카운터 오염)를 제거하는 1차 방어다. `RecordInvalid` rescue는 다른 검증 실패를 삼키지 않는다: 유일성 외 검증은 현 구조에서 발생 불가능하고(author_kind는 항상 유도값, 게시글은 항상 존재), 만약 걸리면 `find_by!`가 `RecordNotFound`로 밖으로 노출시켜 조용히 넘어가지 않는다. (2) 잠금층 — 게시글 조회 동안만 `with_collection_lock`(`sync_recent_posts_service.rb:75-83`). 수집 주기와의 상호작용 검증: 해제가 시각 일치를 요구하므로(MINOR 1) takeover 뒤 늦게 끝난 쪽이 남의 잠금을 지우지 않고, 학습은 `last_attempt_at`을 건드리지 않아 `due?`·COL-001 수집 재개에 영향이 없고, 못 얻으면 busy로 세고 남의 잠금을 건드리지 않는다(테스트 `sync_recent_posts_service_test.rb:108-152`). 잔여는 아래 신규 MINOR 1건.

**MINOR 1(잠금 해제) — 해결.** `release_lock!(locked_at:)` 조건부 UPDATE(`collection_state.rb:44-53`), `RunCycleService`가 `@locked_at`으로 자기 잠금만 놓는다(`run_cycle_service.rb:54, 73-74`). 모델 테스트 2건(`collection_state_test.rb:52-75`)과 주기 테스트 단언이 takeover 보호를 고정한다.

**MINOR 2(API 댓글 수 없는 게시글) — 해결.** `change_scan_due?`에 `api_count.present?`(`instagram_post.rb:34-38`) — 값 모름은 새로고침 판정으로 넘어가 매주기 변경 조회가 사라진다. 미스캔·스캔 양 경계 테스트 있음(`instagram_post_test.rb:94-98`).

**MINOR 3(작성 시각 없는 쌍) — 해결.** `pair_rows`에 `commented_at` NOT NULL 필터(`build_examples_service.rb:55`) — NOT NULL 위반으로 학습 전체가 실패하지 않는다. 테스트가 시각 없는 쌍 제외·나머지 쌍 생성을 확인한다(`build_examples_service_test.rb:128-145`).

**MINOR 4(학습 선점) — 해결.** `claim_learning!(at:, force:)` 원자적 조건부 UPDATE(`bot_setting.rb:81-93`) — check-then-act 경합이 사라졌다. 조건이 `learning_stale?` 판정과 정확히 일치하고(running+신선 → 거부, started_at NULL·10분 경과 → 선점), 재시도(executions ≥ 2)는 force로 종전 의미를 보존한다. 스킵 시 API·AI 미호출을 스텁 부재로 증명하는 테스트 2건(`learn_tone_job_test.rb:101-139`).

**MINOR 5(오류 연결 호출) — 해결.** `computed_status == "error"`면 호출 없이 `connection_broken`(`learn_tone_job.rb:22-27`) — 수집 시작 가드와 같은 취지. 스텁 없이 실행해 호출 시 WebMock이 실패시키는 테스트(`learn_tone_job_test.rb:100-108`).

**커버리지 구멍 — 해결.** 구멍 3(capped 변경 조회 → 이어 보기 완료 → `comments_count` 비움 → 변경 조회 재개)이 1테스트로 고정됐고(`scan_post_service_test.rb:293-310`), 구멍 1·2는 M1·M2 테스트가 맡는다.

### 신규 발견 (MINOR 1건 — 비차단, 다음 수정에 권장)

1. **학습 잠금의 `locked_at`이 실행 내내 고정되어 3분 뒤 노화된다** — `app/services/comment_collections/sync_recent_posts_service.rb:13-18, 75-83` · COL-002. `with_collection_lock`이 서비스 생성 시 고정된 `@now`로 잠금을 찍는다. 학습 실행이 3분을 넘으면(게시글 30개 스캔으로 실제로 가능) 그 시점 이후의 게시글 조회 중에는 잠금이 수집 주기의 takeover 판정(`locked_at <= at - 3분`)에 걸려 겹쳐 스캔될 수 있다. 데이터층 방어(rescue → 갱신 경로)가 있어 실패·중복 행은 없고 손해는 중복 API 호출에 머물러 비차단이지만, 잠금의 방어 효과가 3분 뒤 소진된다. 수정 제안: 게시글마다 새 시각으로 `acquire_lock!`하고 그 반환 시각을 캡처해 `release_lock!(locked_at: 캡처값)`으로 놓는다. 같은 이유로 겹침 시 스레드 재조정의 이론적 오탐 여지도 이 수정으로 줄어든다.

### 관찰(등급 없음)

- `create!`의 비유일성 `RecordInvalid`가 발생하면(현 구조에서 도달 불가) `LearnToneJob`이 이를 `RecordNotFound` → `connection_broken`으로 표기한다 — 사유 문구가 어긋나지만 조용히 넘어가지는 않는다. 현실 경로가 유일성뿐이라 그대로 두어도 된다.

### 회귀 확인

- 기존 전체 테스트(377 runs) 통과 — LRN-002 열 보호·COL-002 멱등·capped/이어 보기·ACC-005·ACC-007·COL-009 등 1회차에 검증한 시나리오가 수정 없이 유지된다.
- `mark_missing_comments_deleted` 범위 축소에 따른 기존 삭제 표시 테스트(`scan_post_service_test.rb:339`)도 여전히 유효하다(사라진 최상위 댓글 경로).
- 화면·잡·쿼리 계약 변경 없음 — 통합 테스트가 그대로 통과한다.

**최종 판정: APPROVED** — BLOCKER 0 / MAJOR 0 / MINOR 1(신규, 비차단) / SUGGEST 0. 신규 MINOR(학습 잠금 시각 고정)는 3단계 착수 전 또는 다음 정비 배치에서 고치는 것을 권한다.
