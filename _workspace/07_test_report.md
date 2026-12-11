# 테스트 보고 (Batch V / Phase 7 — 절약 모드 Full, 2026-12-11)

## 결과 요약
- 전체 `bin/rails test`: **191 runs, 898 assertions, 0 failures, 0 errors, 0 skips** (기존 185 → 191)
- `bin/rubocop`: **69 files inspected, no offenses detected**
- 외부 API 실호출 0건(WebMock 전역 차단 유지), 코드 버그로 보이는 실패 없음

## 파일별 추가·수정 테스트

### test/services/instagram/client_test.rb (+2, 총 21 runs)
- `MEDIA_FIELDS에 caption과 media_product_type이 있고 기본 fields 매개변수에 둘 다 들어간다 (10.1.1, COL-003)`
- `media_list는 since·until_ts를 요청 쿼리 since·until로 보낸다 (10.1.1, COL-003)` — 미지정 시 매개변수에서 빠짐은 기존 테스트가 이미 검증

### test/integration/login_required_test.rb (+2, 총 6 runs)
- `관리자가 없는 비로그인 접근은 최초 설정 화면으로 보내고 로그인 알림을 띄우지 않는다 (SEC-001·002 · F1)` — `/`, `/login`(303), `/instagram_connection` 모두 `/setup/new` 이동
- `관리자가 없어도 GET /setup/new는 순환 리다이렉트 없이 200으로 렌더링된다 (F1 · SEC-002)`
- 기존 테스트(관리자 있음·비로그인 → `/login` + 알림, 로그인 시 보호 화면 접근)는 유지·통과 확인

### test/controllers/sessions_controller_test.rb (+1, 총 11 runs)
- `GET /login redirects to setup when no operator exists (F1 · SEC-001)` — `Operator.delete_all` 후 303 → `/setup/new`

### test/controllers/setups_controller_test.rb (수정 없음 — 기존 구조 유지, 6 runs 통과)

### test/controllers/instagram_connections_controller_test.rb (+1, 총 18 runs)
- `연결 전 절차 안내에 테스터 초대 탭 안내와 비즈니스 Facebook 로그인 문구가 있다 (DSH-004 · 9.5)` — '테스터 초대'·'대기 중인 초대가 있을 때만'·'비즈니스 Facebook 로그인'·'Instagram API(통합 로그인)' 문구 검증

### test/support/external_api_stubs.rb (수정 없음 — 기존 `stub_instagram` 정규식 헬퍼 재사용)

## 리뷰 반영 테스트(Phase 6 뒤)

- 리뷰 WARNING 2건을 테스트로 고정 (Batch V / Phase 7, 화이트리스트 2개 파일만 수정)
- test/controllers/sessions_controller_test.rb (+1): `POST /session without any operator redirects to setup instead of rendering the login form` — 관리자 없음 상태에서 임의 로그인 값 제출 → 303 `/setup/new`, 세션 미생성 (F1 · SEC-001 · SEC-002)
- test/integration/login_required_test.rb (+2):
  - `관리자가 없는 비로그인 POST /instagram_connection은 설정 화면으로 보내고 연결을 만들지 않는다` — `FAKE_TOKEN_1` 제출 → `/setup/new` 이동, `assert_enqueued_jobs 0`(연결 검사 잛 없음), `InstagramConnection.count == 0` (SEC-001 · ACC-002)
  - `관리자가 없는 비로그인 로그아웃은 로그인을 거쳐 최종적으로 설정 화면에 닿는다` — `DELETE /logout` → `/login` → 2-hop으로 `/setup/new` 도달 확인 (F1 · SEC-001)
- 실행: 대상 2파일 20 runs / 137 assertions 통과 → 전체 `bin/rails test` **194 runs / 917 assertions, 0 failures 0 errors 0 skips**
- `bin/rubocop`: 69 files inspected, no offenses detected
- 외부 API 실호출 없음(WebMock 전역 차단 유지, 가짜 토큰 상수만 사용), 관리자 픽스처는 트랜잭션 롤백으로 복원
- 코드 버그: 없음 — 구현 동작이 기대대로, 테스트 추가만으로 고정됨
