# 07_test_report.md — Batch R

## T1 서비스·잡·클라이언트

- 일자: 2026-12-10 · 파이프라인: Full(Phase 7-T1) · 검증: `tmp/rt.sh bin/rails test test/services/instagram test/services/instagram_connections test/jobs` → **67 runs, 289 assertions, 0 failures, 0 errors, 0 skips** · `bin/rubocop` 69파일 0 위반. 외부 API 실호출 0건(WebMock 스텁·FakeInstagramClient만 사용)

### 파일별 테스트 수 (재작성·정비)

| 파일 | 테스트 수 | 상태 |
|:---|:---|:---|
| `test/support/connection_test_data.rb` | — | 공유 헬퍼 신계약 재작성 (T2 위임용) |
| `test/services/instagram/client_test.rb` | 19 | 기존 신계약본 유지 — 빠진 시나리오 없음(보강 불필요 판정) |
| `test/services/instagram/error_classification_test.rb` | 15 | 기존 신계약본 유지 — 빠진 시나리오 없음 |
| `test/services/instagram_connections/verify_service_test.rb` | 15 | 재작성 |
| `test/services/instagram_connections/check_connection_service_test.rb` | 6 | 신설(git mv: refresh_token_service_test 대체) |
| `test/services/instagram_connections/connect_service_test.rb` | 3 | 정비(확인 이력 nil·status active 단정) |
| `test/services/instagram_connections/disconnect_service_test.rb` | 1 | 무변경(계약 의존 없음 확인) |
| `test/jobs/check_instagram_connection_job_test.rb` | 3 | 신설(git mv: refresh_instagram_token_job_test 대체) |
| `test/jobs/verify_connection_job_test.rb` | 5 | 정비(스텁 경로 `graph.facebook.com/me/assigned_instagram_accounts`) |

### Rule ID별 커버 시나리오

- **ACC-002** (검사 3단계): 호출 순서 assigned_accounts → account_info(첫 계정) → media_list(limit 1) → comments(limit 1) · 3단계 전부 passed + 검사 passed · 검사용 토큰 nil(SEC-004) · 연결 속성 계약(id·username·name·counts·token_last4·token_issued_at·connected_at·오류·확인 이력 nil·status active) · check↔connection 연결 · 사용량 기록 · 첫 계정 선택 · data 비어 있음/첫 항목 id 없음 → `no_account` · 오류 코드 매핑 invalid_token/account_type/permission_denied/rate_limited/temporary · 2·3단계 부분 실패 · 게시글 없음 → `no_media` · 스텁 응답 통과(PRD 12.6)
- **ACC-007**: 실패한 새 토큰 검사 → 기존 연결 그대로(1행) · 성공 검사 → 연결 교체(토큰·계정 정보·token_issued_at 갱신)
- **ACC-001**: 연결 1행 유지(교체 방식)
- **10.3 (재시도·멱등)**: TransientError 재발생 + 검사 running·토큰 유지 · 이미 끝난 검사 재실행 없음 · 검사 중 기록 삭제 시 RecordNotFound·연결 미생성 · verify 잡: 재시도 상한(30초·총 2회) 후 temporary 마감 · 분류 밖 오류도 무예외 마감 · record_transient_failure가 끝난 검사 미덮어쓰기
- **ACC-003** (정기 확인): 성공 시 last_check_state success·attempted_at·오류 nil·계정 정보 갱신·사용량 기록 · check 잡: 연결 없음 무할(멱등)·스텁으로 확인 성공
- **ACC-004** (오류 vs 확인 실패): InvalidTokenError·AccountTypeError·PermissionDeniedError → 확인 실패 + 연결 `error` + 봇 정지 / TransientError·RateLimitError·ApiError → 확인 실패만, 연결 `check_failed`, 봇 유지
- **ACC-005**: `account_removed` + 연결 error + 봇 정지 · 이전 error 연결이 확인 성공 → 지난 오류 지움·status active(봇 켜짐은 되돌리지 않음 — 8.1) · 해제 시 봇 정지·기록 전부 삭제(ACC-006, 기존 테스트 유지)
- **SEC-004**: 검사용 토큰 성공·실패 모두 nil, 오류 메시지에 토큰 원문 없음, token_last4만 남음 · 클라이언트 로그·예외 메시지 비노출(기존 테스트)
- **check 잡 재시도 없음(10.3)**: 확인 오류를 서비스가 기록 → 무예외 종료, enqueued_jobs 0

### 공유 헬퍼 사용법 (T2 — 모델·컨트롤러·통합 담당)

- `ConnectionTestData`는 `ActiveSupport::TestCase`에 include됨. `FAKE_TOKEN_1`·`FAKE_TOKEN_2`(끝 4자리 0001·0002)·`ACCOUNT_ID` 상수 유지.
- `create_connection!(**overrides)` — 기본: active 계정(ACCOUNT_ID·"tester"), `token_expires_at` 없음, `last_check_*`·`last_error_*` nil. overrides로 덮어쓴다(예: `last_error_code:` 후 `recompute_status!` 필요).
- `account_info(id: ACCOUNT_ID)`·`assigned_accounts(ids: [ ACCOUNT_ID ])` — 모듈 메서드 + include 인스턴스 메서드 둘 다 호출 가능. `account_type` 키 없음.
- `ConnectionTestData::FakeInstagramClient` — 옵션: `accounts:`(기본 내 계정 1개), `fail_with:`(던질 Instagram::Error), `fail_on:`(실패시킬 호출 심볼 `:assigned_accounts`/`:account_info`/`:media_list`/`:comments` — 생략 시 첫 호출), `media:`(기본 `[{"id"=>"m1"}]`), `usage:`(기본 `{ call_count: 12 }`). `account_info`는 요청한 account_id를 그대로 응답하고, `accounts:`의 username을 반영. `calls`(호출 순서 기록)·`last_usage` 검증 가능. 반복 루프 테스트에서는 연결 행이 계정 id 유일 제약에 걸리므로 각 반복 전 `InstagramConnection.delete_all` 필요.
- WebMock 스텁 경로: `stub_instagram(:get, "v27.0/me/assigned_instagram_accounts", ...)`, `stub_instagram(:get, "v27.0/#{ACCOUNT_ID}", ...)`, `.../#{계정ID}/media`, `.../m1/comments` (호스트 graph.facebook.com, 쿼리 있어도 매칭).

### 버그 의심 목록

- 없음 — 소스 수정 없이 전부 통과.

## T2 모델·컨트롤러·통합

- 일자: 2026-12-10 · 파이프라인: Full(Phase 7-T2) · 검증: `tmp/rt.sh bin/rails test test/models test/controllers test/integration` → **83 runs, 455 assertions, 0 failures, 0 errors, 0 skips** · 전체 스위트 `tmp/rt.sh bin/rails test` → **178 runs, 827 assertions, 0 failures, 0 errors, 0 skips** · `bin/rubocop` 69파일 0 위반. 외부 API 실호출 0건(스텁·가짜만 사용, PRD 12.6)

### 파일별 테스트 수 (재작성·정비)

| 파일 | 테스트 수 | 상태 |
|:---|:---|:---|
| `test/models/instagram_connection_test.rb` | 14 | 재작성(신계약) |
| `test/models/instagram_connection_check_test.rb` | 12 (+2 신설) | `ERROR_GUIDES` 신계약 검증 2건 추가, 나머지 유지 |
| `test/controllers/instagram_connections_controller_test.rb` | 16 | 재작성(신계약) |
| `test/integration/login_required_test.rb` | 4 | `check` 라우트 반영 + 잡 미큐잉 단정 추가 |

### Rule ID별 커버 시나리오

- **ACC-001**: status 3종만 저장(active·check_failed·error, 그 외 4값 실패) · 필수 항목·token_last4 4자 검증 · singleton_key(기본값 0)·instagram_account_id DB 유니크 제약 → RecordNotUnique · 연결 1행, `current`는 그 행 / 없으면 nil
- **8.2 (computed_status)**: 이력 없음 → active · `last_check_state "failed"` → check_failed · `"success"` → active · `last_error_code` 있음 → error · 둘 다 → error(우선순위 오류 > 확인 실패) · 컨트롤러: 확인 실패 배지+안내 / 오류 배지+봇 정지 안내+오류 메시지 / 둘 다 → 오류 우선(확인 실패 문구 미노출)
- **ACC-003**: `record_check!` 성공(코드·메시지 nil)·실패(코드·메시지) 기록 + `last_check_attempted_at` · 만료·갱신 메서드 부재(`expired?`·`expiring?`·`refreshable?`·`days_until_expiry` — respond_to?) · `POST /instagram_connection/check` → CheckInstagramConnectionJob 1건 큐잉, 303 + `checking=1` 리다이렉트 + 안내 문구, 리다이렉트 뒤 show 자동 새로고침 · 연결이 없어도 check 요청 가능(멱등) · show에 옛 문구 4종 미노출("지금 갱신"·"만료까지"·"마지막 갱신"·"발급·갱신 후 24시간")
- **ACC-004**: check_failed 배지 "확인 실패" + "연결 확인에 실패했습니다…" + 확인 오류 메시지 · error 배지 + 오류 메시지
- **ACC-005**: `recompute_status!` — active·check_failed일 때 봇 유지, error일 때만 봇 정지 · `mark_broken!` 코드·메시지 기록 + status error + 봇 정지 · DELETE → 연결·검사 기록 삭제 + 봇 정지 + 303
- **ACC-006**: 연결 없는 DELETE → "연결된 인스타그램 계정이 없습니다." 안내 리다이렉트
- **ACC-002**: 빈 토큰 422 + 검사·잡 0건 · 유효 토큰 → VerifyConnectionJob 1건 큐잉 + running 검사 + token_last4 + 연결 미생성(303) · 진행 중 검사 있으면 재제출 거부(422, 잡 0) · 끊긴 running(11분) 검사는 조회 시 실패 마감 뒤 새 검사(10.3)
- **ACC-007**: 검사 통과 전 연결 미생성(create 후 `InstagramConnection.current` nil)
- **F2·9.5 (화면)**: 연결 전 show — 5단계 절차 안내("API setup with Unified login"·`instagram_basic`·`instagram_manage_comments`·"Instagram Tester"·"비즈니스 포트폴리오", 옛 이름 `instagram_business_*` 미노출) + 비밀번호형 토큰 입력란 + "연결 안 됨" 배지 · 연결 있음 show — 계정 정보·"마지막 확인"·"확인 이력 없음"·"지금 확인"(폼 액션 `/instagram_connection/check`)·"연결 해제"·해제 확인 문구 · 검사 중 show("검사 중" + meta refresh 2초) · 실패 show(해결 안내 + meta refresh 없음) · `no_account` 안내(Tester·초대 문구)
- **SEC-001**: 비로그인 GET show / POST create / POST check / DELETE / delete logout → 전부 로그인 리다이렉트, 잡 큐잉 0건, 검사 기록 0건 · 로그인 뒤 연결 화면 도달·내비 링크·헬스체크 공개(기존 유지)
- **SEC-004**: 토큰 원문(IGAAfake) 화면 미노출, "••••0001"만 표시 · access_token 암호화(DB 원문 미포함, 평문 복원) · `record_api_usage!` 반올림 기록·빈 값 무시
- **F2 (ERROR_GUIDES)**: 키 정확히 7종(invalid_token·permission_denied·account_type·no_account·no_media·rate_limited·temporary), 문구 전부 비어 있지 않음 · permission_denied 문구에 `instagram_basic`·`instagram_manage_comments` 있고 `instagram_business` 없음 · `fail!(no_account)` → 계정 연결 안내 기록

### 버그 의심 목록

- 없음 — 소스(`app/`·`config/`·`db/`) 수정 없이 전부 통과. 참고: `InstagramConnection`은 access_token presence 검증이 없고 `record_check!`는 status를 재판정하지 않는다(computed_status로 화면 판정하는 현재 계약과 일치 — 테스트도 그에 맞춰 작성).

## T3 리뷰 반영(368·응답 형태 오류·잡 마감)

- 일자: 2026-12-10 · 리뷰 WARNING 1·2 반영 코드(368 분기·StandardError 마감·잡 rescue)에 맞춰 테스트 추가·정비 · 검증: `tmp/rt.sh bin/rails test`(전체) → **185 runs, 863 assertions, 0 failures, 0 errors, 0 skips** · `bin/rubocop` 69파일 0 위반 · 외부 API 실호출 0건

### 변경 파일·추가 시나리오

- `test/services/instagram_connections/check_connection_service_test.rb` (+3, 총 9)
  - 계정 제한(368) → `last_check_state "failed"`·`last_check_error_code "368"`·`last_error_code "368"`·상태 `error`·**켜진 봇이 꺼짐** (RPL-010·ACC-005)
  - `assigned_accounts` data 항목이 배열 쌍(TypeError) → 무예외, 확인 실패만, 상태 `check_failed`, 봇 유지 (ACC-004·10.3)
  - `account_info` 응답에 username 없음(RecordInvalid 경로) → 무예외, `connection.reload`로 이전 username 유지, 확인 실패·`check_failed`·봇 유지 (ACC-004·10.3)
- `test/services/instagram_connections/verify_service_test.rb` (+1, 총 16)
  - 오류 코드 매핑에 `AccountRestrictedError` → `account_restricted` 추가, 단독 테스트로 `ERROR_GUIDES["account_restricted"]` 메시지 일치 확인 (RPL-010)
- `test/jobs/check_instagram_connection_job_test.rb` (+2, 총 5)
  - `InstagramConnection.current`가 RecordNotFound → 조용히 마감(멱등)
  - `StatementInvalid`(StandardError) → `Rails.error.report(handled: true, severity: :error)` 1회 호출 확인 후 조용히 마감. minitest 6에는 `Object#stub`이 없어 싱글턴 메서드 임시 교체 헬퍼(`override_singleton`)로 스텁 (10.3)
- `test/models/instagram_connection_check_test.rb` (정비)
  - ERROR_GUIDES 7종 → 8종(실제 키 순서: `account_restricted`는 `rate_limited` 뒤) + 문구 "제한" 확인 (ACC-002)
- `test/controllers/instagram_connections_controller_test.rb` (+1)
  - `account_restricted` 검사 실패가 화면에 계정 제한 안내를 표시하는지 1건 (RPL-010)

### 버그 의심 목록

- 없음 — 소스 수정 없이 전부 통과.
