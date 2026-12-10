# A2 — Instagram Graph API 클라이언트 구현 기록

## 생성 파일
- `app/services/instagram/error.rb`
- `app/services/instagram/client.rb`

## 공개 메서드 시그니처
- `Instagram::Client.new(access_token:)`
- `account_info(fields: ACCOUNT_FIELDS)` → GET /v27.0/me
- `media_list(account_id:, fields: MEDIA_FIELDS, limit: nil, since: nil, until_: nil, after: nil)` — Ruby 예약어 때문에 커서 매개변수명을 `until_`로 씀(호출자 주의). 경로 `GET /v27.0/{계정ID}/media`(오케스트레이터 지적 반영 — 노드 조회가 아닌 media 엣지 호출로 수정)
- `media(media_id:, fields: MEDIA_FIELDS)`
- `comments(media_id:, fields: COMMENT_FIELDS, limit: nil, after: nil)`
- `replies(comment_id:, fields: REPLY_FIELDS, limit: nil, after: nil)`
- `create_reply(comment_id:, message:)` → `{ "id" => ... }`
- `delete_comment(comment_id:)`
- `Instagram::Client.refresh_token(access_token:)` (버전 경로 없음)
- `attr_reader :last_usage` — x-business-use-case-usage 헤더의 type=instagram 항목 4키 정수 Hash, 없거나 파싱 실패 시 nil
- `Instagram::Error.from_response(http_status:, body:)`

## 오류 트리 / 코드 매핑
- `Instagram::Error < StandardError` (code/subcode/http_status/is_transient/user_msg/fbtrace_id)
  - `InvalidTokenError` — 190, 102 (ACC-005)
  - `PermissionDeniedError` — 3, 10, 200..299
  - `RateLimitError` — 4, 17, 32, 613, 80002 · `regain_access_in` accessor(분, 헤더에서 보강, COL-004)
  - `AccountRestrictedError` — 368 (RPL-010)
  - `TransientError` — 1, 2, is_transient true, 5xx, non-JSON 2xx, 타임아웃·네트워크(Net::OpenTimeout/ReadTimeout, ECONNRESET/REFUSED, SocketError, EOFError)
  - `ApiError` — 미분류 (error 객체 없고 5xx 미만이면 여기)
- 클라이언트는 재시도하지 않음(PRD 10.3). 토큰은 쿼리 매개변수 access_token.

## 적용 Rule ID
SEC-004(로그에 메서드·경로·상태코드만, 토큰·URL 전문·본문 비노출), SEC-006, 10.3 재시도 금지, COL-004·ACC-005·RPL-010 기반 오류 분류.

## 자체 점검
- `ruby -c` 두 파일 통과, `bin/rubocop app/services/instagram` → 2 files, no offenses
- 실호출· zeitwerk:check·테스트 실행 미수행(브리핑 금지 준수). 테스트는 Tester가 webmock으로.

## 미해결 사항
- `media_list`의 `until_` 매개변수명 — 예약어 충돌로 사양의 `until:` 대신 사용. 통합 단계에서 호출자(Job)가 이 이름을 써야 함.
- `RateLimitError.regain_access_in`은 오류 본문이 아닌 사용량 헤더 기반이라 클라이언트가 응답 헤더를 받은 경우만 채워짐.
