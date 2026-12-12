# F8 댓글함 — 3-P 구현 기록 (2026-12-12)

## 변경 파일 (신규 3종 + 파셜)

- `app/controllers/comment_inboxes_controller.rb` — index + 행 작업 7 액션
- `app/queries/comment_inboxes/inbox_query.rb` — 목록·필터·상태 탭 매핑·페이지네이션 쿼리
- `app/views/comment_inboxes/index.html.erb` + 파셜: `_tabs` `_filters` `_row` `_reply_area` `_row_actions` `_pagination`

## 필터 파라미터 계약 (3-S·T-INBOX 참조)

GET `comment_inbox_path` 쿼리 파라미터(모두 옵션):

| 파라미터 | 값 | 비고 |
|:---|:---|:---|
| `status` | `all`(기본) / `pending_approval` / `posted` / `hold` / `skipped` / `failed` / `unprocessed` | 알 수 없는 값은 all 처리 |
| `period` | `""` / `today` / `yesterday` / `week` / `custom` | created_at 기준, KST 하루 시작(DSH-001) |
| `from` / `to` | `YYYY-MM-DD` | period=custom일 때만 사용 |
| `instagram_post_id` | 정수 | |
| `q` | 문자열 | username·text LIKE 부분 일치 |
| `page` | 정수 | 50건/페이지, prev/next 링크 |

- 컨트롤러는 마지막 필터를 `session[:comment_inbox_filters]`에 저장하고 행 작업 뒤 같은 필터로 리다이렉트(303)한다.
- Query 반환: `rows`(Row = comment+post+replies+display_status), `total_count`, `tab_counts`(탭 라벨용 7종), `page`, `has_next`.
- 행 작업은 **댓글 id**를 받는다(member 라우트) — 컨트롤러가 상태별 대상 답글을 찾아 서비스에 넘긴다.

## 상태 탭 매핑 (8.5 → 쿼리)

| 탭 | 쿼리 조건 |
|:---|:---|
| 전체 | 없음 |
| 승인 대기 | EXISTS instagram_replies status='pending' |
| 발송 완료 | EXISTS status='posted' |
| 보류 | EXISTS status='hold' |
| 건너뜀 | skip_reason IS NOT NULL |
| 실패 | EXISTS status='failed' |
| 미처리 | 답글 행 없음 AND skip_reason 없음 AND 계정주인 대댓글 없음 |

행 표시 상태(8.5) 우선순위: 계정주인 답변 > 최신 답글 상태 > 건너뜁 > 미처리. failed는 사유 메시지 표시, 생성/발송 실패 구분은 failure_kind로 후속 필요 시 확장.

## 행 작업 → 서비스/잡 매핑 (RPL-001~003·011~013)

| 액션(POST member) | 호출 | 성공 플래시 | 확인 단계 |
|:---|:---|:---|:---|
| approve | `ReplyDeliveries::ApproveReplyService` | 승인했습니다 — 발송이 곧 진행됩니다 | turbo_confirm |
| revise | `ReviseReplyService` (text) | 답글 문구를 수정했습니다 | — |
| reject | `RejectReplyService` (reason 4종 — REJECT_REASONS) | 답글을 거절했습니다 | turbo_confirm |
| manual | `CreateManualReplyService` (text) | 직접 작성한 답글을 발송 대기열에 넣었습니다 | — |
| regenerate | `ReplyGenerations::RegenerateReplyService` | 다시 생성했습니다 — 생성이 곧 진행됩니다 | — |
| delete_posted | `DeletePostedReplyService` | 인스타그램에서 답글을 삭제했습니다 | turbo_confirm |
| retry_send | `SendRepliesJob.perform_later` | 발송 재시도를 큐에 넣었습니다 | — |

서비스 예외(RecordNotFound)는 rescue해 alert 플래시로. RecordNotUnique 등 서비스 내부 처리 결과는 Result.message로 표시.

## 3-S 라우트 요청

```ruby
resource :comment_inbox, only: :index do
  member do
    post :approve
    post :revise
    post :reject
    post :manual
    post :regenerate
    post :delete_posted
    post :retry_send
  end
end
```

사용 헬퍼: `comment_inbox_path`(GET·필터 해시) + `approve_comment_inbox_path(id)` 등 member POST 7종(+index = 행 작업 8종 경로).

## Phase 6 수정 (2026-12-12)

- 결함(T-INBOX 지적): `flash_after` 5개 호출부(approve·revise·reject·manual·delete_posted)가 `성공:` 위치 키워드로 호출해 `ArgumentError: missing keyword: :success_message` 500 — 서비스·큐잉은 정상 수행 뒤 크래시.
- 수정: 5개 호출부를 `flash_after(result, success_message: "…")`로 통일(문구 유지). 컨트롤러 전체 훑기 — regenerate·retry_send·서비스 호출부는 키워드 인자 일치 확인, 동일 유형 결함 추가 없음.
- 검증: `RAILS_ENV=test tmp/rt.sh bin/rails test test/controllers/comment_inboxes_controller_test.rb test/queries/comment_inboxes` — 37 runs, 150 assertions, 0 failures. `bin/rubocop` 해당 파일 0 위반.

## Phase 6-2 수정 (2026-12-12)

- 결함(7-S Brakeman 지적): `inbox_query.rb` unprocessed 탭의 `where("NOT (#{owner_reply_sql})")` 문자열 보간 — heredoc 상수라 실제 안전하지만 Brakeman이 SQL Injection(Weak)으로 경고(게이트 0 경고).
- 수정: 보간 제거 — `where(<<~SQL.squish)`에 `NOT EXISTS (...)` 전체를 인라인하고 사용처가 없던 `owner_reply_sql` 헬퍼는 삭제. SQL 의미 동일(별칭 owner_replies·조건 동일).
- 검증: T-INBOX 37 runs, 150 assertions, 0 failures(회귀 없음) · `bin/brakeman` — No warnings found · `bin/rubocop app/queries/comment_inboxes` — 0 위반.

## Phase 6-3 수정 (2026-12-12 — F8 해당분)

- C1: `RegenerateReplyService::REGENERABLE_STATUSES`에 `"deleted"` 추가(PRD 8.4·9.3 — 댓글함 삭제됨 행 '다시 생성'이 실패하지 않게).
- W3: `inbox_query.rb` pending_approval 탭 조건에 계정주인 대댓글 NOT EXISTS 추가(문자열 보간 없이 heredoc 인라인 — Brakeman 0 유지). 행은 '계정주인이 답변' 표시로 전체 탭에 유지.
- W4: `_row_actions.html.erb`의 '작성하고 발송' 제출 버튼 3곳에 `data-turbo-confirm` 추가.
- 검증: T-INBOX 관련 테스트 통과 · `bin/rubocop` 0 · `bin/brakeman` No warnings found.

## 기타

- 인스타그램 링크: 게시글 `permalink`(새 탭), 행 공통 '인스타그램에서 열기'. 답글 permalink는 11.3에 열이 없어 게시글 링크만 둔다.
- 출처(AI/운영자): 답글 행에 운영자 작성 표시 열이 없어(11.3) `mode`(auto/approval)로만 표시 — 3-S에서 계약 확인 필요.
- ko.yml 미사용(3-S 소유) — 화면 문구는 뷰에 한국어 하드코딩. 상태는 색+텍스트 병기(12.5), 회색계+의미 색 최소(13.1).
- 자체 검증: `bin/rubocop app/controllers/comment_inboxes_controller.rb app/queries/comment_inboxes app/views/comment_inboxes` — 0 위반. 전체 테스트·zeitwerk·서버는 금지 규칙에 따라 미실행.

## Phase 6-4 (2026-12-12 — 마무리)

- C1 후속(N4): `regenerate_reply_service_test.rb`에 deleted 재생성 회귀 테스트 1건 추가 — 새 pending 행 생성·이전 deleted 행 유지(RPL-011·PRD 8.4). 실행은 generate 테스트(SCRIPTED 클라이언트 정의) 뒤에 로드해야 한다(기존 파일 간 의존).
- 검증: T-INBOX 포함 79 runs, 0 failures · `bin/rubocop` 0.
