# F2 조회 코어 구현 기록 (Batch B 기반 파형, 2026-12-11)

## 생성·수정 파일

- `app/services/comment_collections.rb` — 수정: 상수 7종, `PostEntry` 구조체, `cycle_wide_error?`·`handle_instagram_error` 추가(기존 `Paused`·`ConnectionBroken` 유지)
- `app/services/comment_collections/sync_posts_service.rb` — 신규: 게시글 목록 동기화(upsert, 스토리·기간 필터, 커서 이어 보기)
- `app/services/comment_collections/scan_post_service.rb` — 신규: 게시글 하나의 댓글 조회(변경/새로고침 조회, 대댓글 이어 보기, 삭제 표시, 실패 기록)
- `app/services/comment_collections/sync_recent_posts_service.rb` — 신규: 학습용 공개 진입점(대상 게시글 판정 → ScanPost 위임)

## 변경 요약

- 공동 오류 대응을 `CommentCollections.handle_instagram_error` 한 곳에 둠: RateLimit → `state.pause_for_rate_limit!` 뒤 `Paused`(COL-004), 토큰 무효·권한(계정 유형 포함)·계정 제한 → 최신 연결 행 재조회 후 `token_issued_at` 비교로 ACC-007 가드를 지나 `mark_broken!`(봇 정지는 `InstagramConnection#recompute_status!` 한 곳에서, ACC-005·RPL-010) 뒤 `ConnectionBroken`
- SyncPostsService는 `instagram_media_id` upsert, `comments_count`·`scan_*`·`scanned_at`은 건드리지 않음(변경 감지 기준선 보호, COL-007), `paging.next` URL은 있는지만 보고 커서만 사용(SEC-004)
- ScanPostService: 페이지당 50건, 게시글당 최상위 최대 `max_pages`(이어 보기 호출은 별도 상한으로 `max_pages`를 소진하지 않는다 — `@top_pages`와 `@pages` 분리), 대댓글은 응답 묶음(`replies.data`)도 저장하고 이어 보기는 댓글당 5페이지·조회당 10페이지 상한, `pages`는 최상위+대댓글 호출 합계. 변경 조회에서 새 행이 없는 페이지(묶음의 새 행 포함)에서 멈추고 그 뒤 이어 보기 호출은 하지 않음(COL-007). 기존 댓글 행은 본문·좋아요·숨김·last_seen_at·deleted_on_instagram만 갱신(LRN-002), 새 행만 `author_kind`·`collected_with_bot_on`·`created_at` 기록. completed 시 `last_seen_at < scan_started_at` 댓글을 삭제 표시, 여러 주기에 걸쳐 마침(continued)이면 `comments_count`를 nil로 비워 다음 변경 조회 유도. 실패 시 `record_scan_failure!` + 실패 페이지 커서 보존(COL-008)
- SyncRecentPostsService: `paused?` 가드, 게시글 동기화(max_pages: 1) 후 `scan_retryable?` → `change_scan_due?`/`refresh_due?`로 모드 판정(COL-007), 학습은 게시글당 50페이지 한도로 호출. `Result.post_ids`로 이번 동기화 게시글 ID를 돌려준다 — 말투 학습이 학습 범위(최근 게시글) 쌍 추출 한정에 쓴다(LRN-009)

## 적용 Rule ID

COL-002 · COL-004 · COL-006 · COL-007 · COL-008 · ACC-005 · ACC-007 · RPL-010 · SEC-004 · LRN-002

## 자체 체크리스트

- [x] 외부 API 호출은 Service 객체로만, 재시도 상한 존재(대댓글 이어 보기·페이지 상한)
- [x] `params`·`request`·`Current` 미사용, 진입점 `#call`, 시각은 주입된 `now`만 사용
- [x] 모델은 서비스 상수를 참조하지 않음(서비스가 모델 상수 `TRANSIENT_ERROR_CODE`만 참조)
- [x] `ToneLearnings` 상수 미참조 — `post_limit:`는 호출자가 넘김
- [x] LRN-002 — 기존 댓글 행의 `author_kind`·`collected_with_bot_on`·`created_at`·`parent_id`·`username`·`commented_at` 미갱신
- [x] 클래스 선언 `class CommentCollections::XxxService` 형태, frozen_string_literal, 2칸 들여쓰기, 한국어 주석+Rule ID

## 검증 결과

- `bin/rubocop`: 85 files inspected, no offenses
- `bin/rails zeitwerk:check`: All is good!
- `tmp/rt.sh bin/rails test`: 194 runs, 917 assertions, 0 failures, 0 errors, 0 skips(기존 규모 유지 — 리뷰 수정 4건 반영 후 재실행 결과)

## 미해결 사항·판단 근거

- `continued` 판정은 진입 시 `scan_cursor.present?` 기준으로 구현(명세 0단계 그대로). completed에서 `comments_count`를 비우는 조건도 이 `continued` 값을 쓴다
- 대댓글 이어 보기의 "댓글당 5페이지"는 해당 댓글 이어 보기 시작 시점의 누적 대댓글 페이지 수를 기준으로 계산하고, "조회당 10페이지"는 전역 누적 상한으로 함께 지킨다
- 테스트는 뒤 파형(7-P)에서 테스터가 작성 — 이 파형에서는 기존 테스트 회귀 없음만 확인

## 오케스트레이터 검증 보강 (2026-12-11)

- 코드 대조 지적 4건을 개발자가 수정(대댓글 묶음 `replies.data` 저장 누락·변경 조회 멈춤 뒤 이어 보기 생략·페이지 상한은 최상위 페이지 수로 집계·`Result.post_ids`)
- 스모크 검사(`tmp/smoke_f2.rb` — 테스트 환경·가짜 클라이언트만, 외부 호출 없음, 38개 확인)로 찾아 오케스트레이터가 직접 고침:
  1. `ScanPostService#call` — 마지막 페이지(다음 커서 없음)에서 반복이 끝나지 않아 첫 페이지를 페이지 상한까지 다시 불렀다(새로고침 조회가 게시글마다 상한만큼 호출 — 학습 경로는 게시글당 50회) → `break if cursor.blank?`
  2. `SyncRecentPostsService` — `paused?`·`scan_retryable?`에 시각을 위치 인자로 넘겨 실행 즉시 `ArgumentError`(학습 경로 전체가 깨짐) → 키워드 인자(`at:`)로 수정
- 스모크가 확인한 경로: 대상 기간·스토리 제외 목록 동기화, `comments_count` 열 보호, 변경 조회 조기 멈춤, 대댓글 묶음·이어 보기 저장과 상위 연결, 여러 주기에 걸친 새로고침(커서 이어 보기·삭제 표시·댓글 수 비우기), 게시글별 실패 격리(일시·미분류), 한도 초과 멈춤, 토큰 무효 전파와 봇 정지, 토큰 교체 뒤 끊지 않음, 학습 진입점의 조회 생략(COL-007), `paging.next` URL 미저장(SEC-004)
- 재검증: `bin/rubocop` 86 files·0 offenses · `bin/rails zeitwerk:check` 통과 · `tmp/rt.sh bin/rails test` 194 runs·917 assertions·0 failures · 개발 DB 기존 행 보존(게시글·댓글 0행)
