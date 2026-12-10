# 03_implementation.md — Batch R

## D1 클라이언트·오류 계층

- `app/services/instagram/client.rb`
  - `BASE_URL`을 `https://graph.facebook.com`으로 교체, `API_VERSION v27.0` 유지(SEC-006)
  - `assigned_accounts(fields: ASSIGNED_ACCOUNT_FIELDS)` 추가 — `GET /v27.0/me/assigned_instagram_accounts`, `fields=id,username`(`/me`는 시스템 사용자, ACC-001)
  - `account_info(account_id:, fields: ACCOUNT_FIELDS)`로 변경 — `GET /v27.0/{계정ID}`, 계정ID `to_s`로 경로 구성. 필드에서 `user_id`·`account_type` 제거, `id username name followers_count media_count`
  - `media_list`에서 `since`·`until_` 인자와 쿼리 제거(D7 — 미확인 매개변수 미기재)
  - `refresh_token`(인스턴스·클래스) 제거(ACC-003 갱신 API 없음), `request`·`build_uri`의 `versioned:` 분기 제거해 단순화
  - `media`·`comments`·`replies`·`create_reply`·`delete_comment`·사용량 헤더 파싱·`attach_regain_access`·오류 변환·로깅(SEC-004 방식) 무변경
- `app/services/instagram.rb`
  - `AccountTypeError < PermissionDeniedError` 추가 — 네임스페이스 파일 안에 둠(Zeitwerk 지연 로딩 대응)
  - `Error.from_response`에 `promote_account_type` 추가: 분류가 `PermissionDeniedError`(정확히)이고 코드 10 + `error_user_msg`/`message`가 `ACCOUNT_TYPE_MESSAGE_PATTERN = /account type/i`(freeze)이면 `AccountTypeError`로 승격, 그 외는 기존 분류 유지
  - 주석 갱신: 권한 이름 `instagram_basic`·`instagram_manage_comments`
- `test/support/external_api_stubs.rb` — `INSTAGRAM_BASE_URL = "https://graph.facebook.com"`, 예시 주석을 `me/assigned_instagram_accounts`로
- `test/services/instagram/client_test.rb` — 22 테스트: `assigned_accounts`·`account_info`(문자열 아닌 계정ID 포함)·`media_list`(since/until 부재) 신설, `refresh_token` 테스트 제거, 사용량 헤더·COL-004·10.3(1회 호출)·SEC-004 유지
- `test/services/instagram/error_classification_test.rb` — 12 테스트: 코드 10 + 계정 유형 문구 → `AccountTypeError`(`assert_kind_of`로 `PermissionDeniedError` 동시 확인), 코드 10 다른 문구 → `PermissionDeniedError`, 코드 10 이외 + 문구 → 승격 안 함. 기존 분류 시나리오 유지

검증: `bin/rubocop` 0 위반(68파일) · `bin/rails zeitwerk:check` 성공 · `tmp/rt.sh bin/rails test test/services/instagram` 34 runs 86 assertions 0 failures 0 errors.

다음 위임(D2)용 참고 — 클라이언트 시그니처:
- `Client.new(access_token:)`
- `assigned_accounts(fields: %w[id username])` → `{ "data" => [ { "id", "username" } ] }`
- `account_info(account_id:)` → `{ "id", "username", "name", "followers_count", "media_count" }`
- `media_list(account_id:, limit:, after:)` / `media(media_id:)` / `comments(media_id:, limit:, after:)` / `replies(comment_id:, limit:, after:)`
- `create_reply(comment_id:, message:)` → `{ "id" }` / `delete_comment(comment_id:)`
- `last_usage`(사용량 헤더) / 오류: `InvalidTokenError·PermissionDeniedError·AccountTypeError·RateLimitError(regain_access_in)·AccountRestrictedError·TransientError·ApiError`
- `refresh_token`은 더 이상 없음 — 연결 서비스·잡·모델의 갱신 경로 제거 대상

## D2 연결 도메인·화면

- 마이그레이션 `db/migrate/20261210070240_rework_instagram_connection_token_lifecycle.rb`(D6)
  - `up`: `token_refreshed_at`·`token_expires_at` 제거, `last_refresh_*` 4열 → `last_check_*` 이름 변경, 상태값 전환(`expiring`→`active`, `refresh_failed`→`check_failed`)
  - `down`: 이름 되돌림, `check_failed`→`refresh_failed`, `token_refreshed_at` 추가, `token_expires_at`을 `datetime(connected_at, '+60 days')`로 채운 뒤 not null
- `app/models/instagram_connection.rb` — `STATUSES = %w[active check_failed error]`, `computed_status`(오류 > 확인 실패 > 정상, 8.2 주석 유지), `record_check!(state:, code:, message:)` 신설. `EXPIRING_WINDOW`·`ESTIMATED_TOKEN_LIFETIME`·`REFRESH_MIN_AGE`·`ACCOUNT_TYPES`·만료·갱신 메서드 제거, `token_expires_at` presence 제거. `recompute_status!`·`mark_broken!`·`record_api_usage!`·`current` 무변경(ACC-005 결선 유지)
- `app/models/instagram_connection_check.rb` — `ERROR_GUIDES` 7종(권한 문구를 `instagram_basic`·`instagram_manage_comments`로, `no_account` 신설·`no_media` 앞), 상단 주석 7종 갱신. 나머지 무변경
- `verify_service.rb` — `NotProfessional` 제거, `NoAccount` 신설. ①단계: `assigned_accounts["data"]` 첫 항목 → `account_info(account_id:)`(id 없으면 NoAccount, `account_type` 비교 제거). rescue 순서에 `AccountTypeError`(PermissionDeniedError보다 먼저)·`NoAccount` 추가. ②③·이후 흐름 무변경
- `connect_service.rb` — `token_refreshed_at`·`token_expires_at` 할당 제거, `last_check_*` 4열 nil 초기화로 교체
- `check_connection_service.rb` 신설(`git mv`로 refresh_token_service 대체) — `initialize(connection:, client:)`, `call`은 `attempt!` + `ensure recompute_status!`, Instagram 오류를 밖으로 던지지 않음(10.3). `attempt!`: assigned_accounts에 연결 계정 id가 없으면 `account_removed`로 `record_check!`+`mark_broken!`(ACC-005) / 성공 시 계정 정보 갱신 + 지난 오류 지움 + `record_api_usage!` + `record_check!(success)` / 무효·권한·계정유형 오류는 mark_broken!, 그 외(Instagram::Error·KeyError·ArgumentError)는 `record_check!(failed)`만
- `check_instagram_connection_job.rb` 신설(`git mv`로 refresh_instagram_token_job 대체) — `discard_on DeserializationError`, 재시도 없음
- `config/routes.rb` — `post "instagram_connection/check" as: :check_instagram_connection`으로 교체
- `instagram_connections_controller.rb` — `refresh` → `check`(`CheckInstagramConnectionJob.perform_later`, redirect `checking: "1"`, notice "연결을 확인하고 있습니다…"), `show` 자동 새로고침 조건 `params[:checking]`
- `config/recurring.yml` — `check_instagram_connection:`(class `CheckInstagramConnectionJob`, 스케줄 유지) + 주석 갱신
- `app/helpers/instagram_connections_helper.rb` — `STATUS_TEXT`·`STATUS_CLASS` 3종(`check_failed` "확인 실패", amber 클래스는 옛 refresh_failed 것 재사용), `LAST_CHECK_TEXT` + `last_check_text`(nil→"확인 이력 없음", failed+메시지 덧붙임)
- 화면 — `_status_notice`: `check_failed` 분기(확인 실패 문구 + last_check_error_message), `expiring` 삭제. `_account_info`: "마지막 확인" 행 신설(시각 + last_check_text), 만료·갱신 행·refreshable 안내 삭제, "지금 확인" 버튼(`check_instagram_connection_path`). `_setup_guide`: 5단계 Unified Login 절차·링크로 교체(basic/manage_comments 권한, Tester 추가·초대 수락, 토큰 1회 표시)
- `_token_form`·`_check_result`·`show`·`disconnect_service.rb`·`verify_connection_job.rb` — 변경 불필요하여 무변경

검증(D2): `bin/rubocop` 0 위반(69파일) · `bin/rails zeitwerk:check` 성공 · `tmp/rt.sh bin/rails db:migrate` + `tmp/rt.sh env RAILS_ENV=test bin/rails db:prepare` 성공 · 잔존 참조 grep(app·config·db/schema.rb) 0건. 관측용 테스트(사양상 통과 목표 아님): 42 runs — 2 failures, 36 errors, 전부 옛 계약 테스트(`token_expires_at` 25건, `assigned_accounts` Fake 미구현 6건, `last_refresh_state` 1건, `RefreshInstagramTokenJob` 상수 1건, failure 2건). 깨진 테스트 파일: `test/models/instagram_connection_test.rb`, `test/services/instagram_connections/{verify,connect,refresh_token,disconnect}_service_test.rb`, `test/jobs/{refresh_instagram_token_job,verify_connection_job}_test.rb`, 지원 `test/support/connection_test_data.rb` — Tester 재작성 대상. 테스트 파일은 수정하지 않음.

### 리뷰 반영(Phase 6, WARNING 2건)

- `check_connection_service.rb` — 마지막 rescue를 `StandardError`로 확장(응답 형태가 예시와 다를 때 TypeError·URI::InvalidURIError·RecordInvalid 등도 기록, 10.3). rescue 순서: 무효·권한·계정유형 → `AccountRestrictedError`(신설, 코드 368 — 재시도 금지·봇 정지, RPL-010/ACC-005) → `StandardError`
- `check_instagram_connection_job.rb` — `perform`에 마감 처리 추가(verify_connection_job 방식 통일): `RecordNotFound` 무시(멱등), `StandardError`는 `Rails.error.report`(다음 주기 재시도)
- `verify_service.rb` — `step`에 `AccountRestrictedError → "account_restricted"` 분기 추가(`RateLimitError` 다음, `Instagram::Error` 앞)
- `instagram_connection_check.rb` — `ERROR_GUIDES`에 `account_restricted` 추가, 주석 7종→8종
- 검증: `bin/rubocop` 0 위반(69파일) · `bin/rails zeitwerk:check` 성공 · 관측용 테스트 46 runs 1 failure — `InstagramConnectionCheckTest#test_ERROR_GUIDES는_7종_안내를_담고…`(옛 계약: 7종 단언 → 이제 8종, Tester 재작성 대상). 그 외 D2 옛 계약 깨짐은 앞 절과 동일
- 마이그레이션 상태값 전환 열 수정(리뷰 지적 반영) — `last_check_state`가 아니라 `status` 열을 바꾸도록 `up`/`down` 교정, 두 DB rollback→재마이그레이션으로 검증(시드 행 `expiring`→`active`, `refresh_failed`→`check_failed` 확인 후 삭제)
