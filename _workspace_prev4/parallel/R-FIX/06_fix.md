# 06_fix.md — Batch B 리뷰 지적 수정(Phase 6, 2026-12-11)

- 검증: `tmp/rt.sh bin/rails test` → **377 runs · 1,807 assertions · 0 failures · 0 errors** / `bin/rubocop` → **112 files, 0 offenses**
- 대상: 리뷰 보고서(`_workspace/05_review.md`) MAJOR 2 · MINOR 5 · 커버리지 구멍 1건(구멍 3)

## M1 — 삭제 표시를 "끝까지 본 범위"로 한정 (LRN-001 · PRD 11.2)

`app/services/comment_collections/scan_post_service.rb`
- `fetch_follow_up_replies`를 `reconcile_threads`로 교체하고 설계 안 대로 `fetch_thread_replies`(끝까지 봤으면 true / 상한에 걸리면 false)·`mark_unseen_replies_deleted`(스레드 단위 삭제 표시)를 추가했다. `@comment_reply_pages_started` 인스턴스 변수는 스레드 로컬 `started`로 대체해 삭제했다.
- `mark_missing_comments_deleted`는 최상위 댓글(사라진 댓글 + 그 대댓글)만 다룬다. `finish`의 `completed` 분기는 그대로 이를 부른다(대댓글 판정은 `reconcile_threads`가 이미 마쳤다).

테스트(`test/services/comment_collections/scan_post_service_test.rb`) 4건 추가:
1. 이어 보기가 댓글당 상한(5페이지)에 걸린 스레드 — 상한 밖 대댓글 행이 `completed` 뒤에도 `deleted_on_instagram` false로 유지된다.
2. 끝까지 본 스레드 — 이번 조회에 못 본 대댓글만 삭제 표시, 본 행·다른 스레드는 그대로.
3. 사라진 최상위 댓글과 그에 달린 대댓글이 함께 삭제 표시된다.
4. 기존 "변경 조회는 새 행이 없는 페이지에서 멈춘다" 테스트에 `c-old` 미삭제 단언 추가(멈춘 페이지 스레드는 삭제 표시 없음).

## M2 — 학습과 수집 주기의 동시 스캔 차단 (COL-002 · COL-009)

`app/services/comment_collections/sync_recent_posts_service.rb`
- `with_collection_lock` 추가 — 게시글 조회 직전 `acquire_lock!`, `ensure`에서 `release_lock!(locked_at: @now)`. 잠금 실패 시 false → `busy += 1`. `Paused`·`ConnectionBroken`은 전파되고 잠금은 ensure에서 풀린다.
- `Result`에 `busy_posts` 필드 추가.

`app/services/comment_collections/scan_post_service.rb` · `sync_posts_service.rb`
- 저장 경합 방어: `find_by` nil → `create!`가 유니크 제약에 걸리면 재조회해 갱신 경로로 보낸다. 갱신(`update_comment!` / `update_post!`)·생성(`create_comment!`)을 private 메서드로 분리 — 갱신 내용은 종전과 동일(LRN-002 열 보호 유지).
- **설계와 달리 판단한 점**: `ActiveRecord::RecordNotUnique`만이 아니라 `ActiveRecord::RecordInvalid`도 함께 rescue한다. 앱 수준 uniqueness 검증이 DB 인덱스보다 먼저 같은 충돌을 `RecordInvalid`로 내고, 실제 동시 경합에서도 검증 통과 뒤 인덱스가 걸리는 두 경로가 모두 일어난다. rescue 뒤 `find_by!`로 같은 행을 갱신하므로 다른 이유의 `RecordInvalid`(그런 경우가 없어 보이지만)는 `RecordNotFound`로 밖으로 노출된다.

테스트:
- `sync_recent_posts_service_test.rb` — 남의 잠금(2분 전)이 있으면 조회 없이 `busy_posts == 1`(남의 잠금은 건드리지 않음) / 조회 뒤 잠금이 풀려 있는지 2건 추가.
- `scan_post_service_test.rb` — 저장 경합: 행을 미리 저장해 두고 첫 `find_by`만 nil을 돌려주게 싱글턴 메서드를 교체(ensure로 복원) → 행 1개·`new_comments == 0`·예외 없음.

## MINOR 1 — 잠금 해제는 자기가 찍은 잠금만

- `collection_state.rb`: `release_lock!(locked_at: nil)` — 조건부 UPDATE, 성공 시 인스턴스 값 동기화. 인자 없으면 무조건 지운다(종전 동작).
- `run_cycle_service.rb`: 잠금 획득 시 `@locked_at = @now` 저장, ensure에서 `release_lock!(locked_at: @locked_at)`.
- 테스트: `collection_state_test.rb` 2건 추가(같은 시각만 지움 / takeover된 새 주기의 잠금 보호), `run_cycle_service_test.rb` 기존 locked 테스트에 "건너뛴 주기는 남의 잠금을 지우지 않는다" 단언 추가.

## MINOR 2 — API 댓글 수 없으면 변경 조회 대상 아님 (COL-007)

- `instagram_post.rb`: `change_scan_due?`에 `api_count.present?` 추가.
- 테스트: `instagram_post_test.rb`에 `api_count: nil` 경계 테스트 추가(값 모름은 새로고침 판정으로).

## MINOR 3 — 작성 시각 없는 대댓글은 쌍에서 제외

- `build_examples_service.rb`: `pair_rows`에 `.where.not(instagram_comments: { commented_at: nil })` 추가.
- 테스트: `build_examples_service_test.rb` — `commented_at: nil` 대댓글은 빠지고 다른 쌍은 만들어진다(학습 실패 없음) 추가.

## MINOR 4 — 학습 선점 원자화 (LRN-006)

- `bot_setting.rb`: `claim_learning!(at:, force:)` 추가(조건부 UPDATE). `start_learning!`은 다른 호출부가 있어 유지한다.
- `learn_tone_job.rb`: perform 맨 앞 두 단계를 `return unless setting.claim_learning!(at: Time.current, force: executions >= 2)` 하나로 교체.
- 테스트: `learn_tone_job_test.rb` — 기존 "10분 안이면 그대로 둔다" 테스트에 "API·AI를 부르지 않는다"(스텁 없음) 주석 보강 + 재시도 실행(`executions = 2`)은 진행한다 테스트 추가.

## MINOR 5 — 오류 연결로 API를 부르지 않음 (ACC-005)

- `learn_tone_job.rb`: 연결 nil → `fail_with("unconnected")`, `computed_status == "error"` → **호출 없이** `fail_with("connection_broken")`. private `fail_with(code)` 헬퍼를 두고 `fail_learning`도 이를 쓴다.
- 테스트: `learn_tone_job_test.rb` — 오류 연결 상태에서 WebMock 스텁 없이 실행 → `failed/connection_broken` 추가(호출이 나면 WebMock이 예외를 내 실패한다).

## 커버리지 구멍 3 — capped 변경 조회 → 이어 보기 → 완료 → 변경 조회 재개

- `scan_post_service_test.rb` — capped 변경 조회(커서 `cur4` 남음, 이때 `change_scan_due?` false) → 새로고침으로 이어 보기 완료(`comments_count` 비움) → `change_scan_due?(api_count: 99)`가 다시 true. 흐름 1테스트로 고정.

## 바꾼 기존 테스트와 이유

- `run_cycle_service_test.rb` "다른 주기가 3분 안에 실행 중이면…" — MINOR 1 동작(남의 잠금 보호) 단언 추가.
- `scan_post_service_test.rb` "변경 조회는 새 행이 없는 페이지에서 멈춘다…" — M1 동작(멈춘 페이지 미삭제) 단언 추가.
- 그 외 기존 테스트는 수정 없이 통과했다(동작 보존 확인).

## 미해결·남긴 사항

- 리뷰 SUGGEST 3건(숨김 댓글 학습 포함 여부·학습 페이지 예산·수집 댓글 수 정의)은 제품 판단 사항으로 이번 범위 밖이다.
- `run_cycle_service_test.rb`에서 두 프로세스 경합(takeover 뒤 옛 주기의 ensure)을 실제 재현하지는 못했다 — 잠금 시각 매칭의 핵심은 `collection_state_test.rb` 모델 단위 테스트로 고정했다.
