# C1 구현 기록 — Batch C 기반 파형 (3단계 저장 구조·모델·Instagram 클라이언트 확장)

## 마이그레이션
- `db/migrate/20261212080404_create_instagram_replies_and_comment_skip_columns.rb` (단일 마이그레이션)
- `instagram_replies` 열: `instagram_comment_id`(not null FK, 인덱스는 아래 부분 유니크로 대체 — `index: false`) · `status`(not null, default "pending") · `text`(not null text) · `text_history`(text, JSON 배열) · `hold_reason` · `failure_kind` · `failure_message` · `mode`(not null) · `model` · `generation_count`(default 1) · `prompt_tokens` · `completion_tokens` · `instagram_reply_id` · `posted_at` · `approved_at` · `rejected_reason` + timestamps
- GEN-011 부분 유니크 인덱스: `index_instagram_replies_on_instagram_comment_id` UNIQUE WHERE `status IN ('pending','posting','posted')` — `t.references` 기본 인덱스와 이름이 겹쳐 `index: false`로 두고 부분 유니크 인덱스만 생성
- `instagram_comments` 추가: `skip_reason`(string) · `skip_at`(datetime)

## 모델 메서드 시그니처 (계약 그대로)
- `app/models/instagram_reply.rb` — `STATUS`·`FAILURE_KINDS`·`MODES` 상수, `.active`(pending/posting/posted), `serialize :text_history`(JSON)
  - `mark_posting!(at: Time.current)` — updated_at 갱신, status: posting
  - `mark_posted!(instagram_reply_id:, posted_at: Time.current)` (RPL-007)
  - `mark_failed!(kind:, message: nil, at: Time.current)` — kind 검증(FAILURE_KINDS 밖 ArgumentError), 같은 행에서 `mark_posting!` 재복귀 가능
  - `mark_hold!(reason:, at:)` · `mark_rejected!(reason:, at:)` · `mark_deleted!(at:)` · `approve!(at:)`(status pending 유지) · `revise_text!(text, at:)`(text_history push)
- `app/models/instagram_comment.rb` — `record_generation_skip!(reason, at: Time.current)` 추가(이외 무변경)

## 오류 계층·코드 매핑 (`app/services/instagram.rb`)
- 신규 `ReplyTargetError < Error` (대상 삭제·숨김 — 10.1.1 표)
- 상수: `REPLY_TARGET_CODES = []`(14장 #6 실등록 때 조정) · `REPLY_ACCOUNT_RESTRICTED_CODES = [368]` · `REPLY_AUTH_CODES = [190, 102]` · `REPLY_TEMPORARY_CODES = [1, 2, 4, 17, 32, 613, 80002]`
- `Instagram.reply_failure_kind(error)` → failure_kind 문자열. 클래스 우선 판정(InvalidTokenError→auth · AccountRestrictedError→account_restricted · ReplyTargetError→target_gone · TransientError/RateLimitError→temporary), ApiError·PermissionDeniedError는 코드 계열(REPLY_TARGET_CODES → target_gone, 368 → account_restricted, 그 외 unknown), Error 외 예외는 temporary. 기존 수집·학습·연결 분류 무변경

## 클라이언트 (`app/services/instagram/client.rb`)
- `create_reply(comment_id:, message:)` — `POST /{댓글ID}/replies`, message는 POST 본문 JSON(Content-Type: application/json, `set_body` 헬퍼 추가), access_token은 쿼리 유지. 성공 시 응답 `id` 문자열 반환
- `request`에 `body:` 인자 추가 — GET·DELETE 경로와 기존 post(params:) 동작 무변경

## 검증 결과
- `bin/rails db:migrate`(dev) 성공 · `db:test:prepare` 성공 · `zeitwerk:check` 통과 · `bin/rubocop` 0 offense(114 files)
- `RAILS_ENV=test tmp/rt.sh bin/rails test`: **382 runs, 1813 assertions, 1 failures, 0 errors**
- 스모크(rails runner, test env, 외부 호출 없음): 전이 pending→approve→posting→failed→posting→posted→revise→deleted, skip 기록, GEN-011 유니크(RecordNotUnique), reply_failure_kind 4케이스 — 모두 통과

## 미해결 1건 (7-P Tester 소유 — test/는 화이트리스트 밖이라 수정하지 않음)
- `test/services/instagram/client_test.rb:117` "create_reply는 … URL 인코딩해 보낸다" — 구(쿼리 방식) 사양을 단언하는 기존 테스트로, PRD v0.8(POST 본문) 계약 변경으로 실패한다. 실제 요청은 본문 JSON으로 정상 전송됨(WebMock 요청 기록으로 확인). 7-P에서 테스트를 POST 본문 단언으로 재작성 필요
