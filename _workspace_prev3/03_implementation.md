# Batch V / Phase 3 구현 기록 (2026-12-11, Developer)

- 파이프라인: Full · 테스트 파일 작성 없음(Tester 전담) · 적용 규칙: SEC-001·002, COL-003, PRD 10.1.1, DSH-004/9.5

## 변경 파일

1. `app/services/instagram/client.rb`
   - `MEDIA_FIELDS`에 `caption`·`media_product_type` 추가(10.1.1 계약 순서대로), 주석을 "2026-12-11 실연결에서 조회 확인"으로 갱신
   - `media_list`에 시각 조건 추가: 키워드 인자 `since: nil, until_ts: nil`(유닉스 초) → 요청 매개변수 `"since"`·`"until"`(`params.compact`로 값 없으면 생략). 주석 갱신
   - **브리핑과의 차이**: `until`은 Ruby 예약어라 키워드 인자 이름으로 쓸 수 없어(RuboCop Lint/Syntax 오류 확인) `until_ts:`로 받는다. API 매개변수 이름은 `"until"` 그대로다
2. `app/controllers/concerns/authentication.rb`
   - `require_login`: 미로그인 + `Operator.none?`이면 `redirect_to new_setup_path`(알림 없음), 관리자가 있으면 기존대로 로그인 화면(SEC-001). 조회는 미로그인 요청에서만 실행
3. `app/controllers/sessions_controller.rb`
   - `new`: 첫 줄에서 `Operator.none?`이면 `new_setup_path`로 303 리다이렉트. `logged_in?` 분기 유지
4. `app/views/instagram_connections/_setup_guide.html.erb`
   - 3·4단계 문구를 PRD F2 전제 3·4단계 내용으로 갱신(3단계: 탭 영문명·기본 구성에 권한 포함·왼쪽 메뉴 표시명 / 4단계: PC 인스타그램 웹에서 수락, '테스터 초대' 탭은 대기 초대가 있을 때만 표시). 링크 2개·마크업 구조 유지

## 검증 결과

- `bin/rubocop`: 69 files, **0 위반** (통과)
- `bin/rails zeitwerk:check`: **통과** ("All is good!")
- 참고 실행 `bin/rails test test/services/instagram/client_test.rb test/controllers/sessions_controller_test.rb test/controllers/setups_controller_test.rb test/integration/login_required_test.rb`: **39 runs, 162 assertions, 0 failures, 0 errors** — 기존 테스트 깨짐 없음
- 전체 `bin/rails test`는 실행하지 않음(오케스트레이터·Tester 몫)

## 미해결 사항

- `media_list`의 `since:`·`until_ts:`를 쓰는 호출부는 아직 없음(2단계 F4 수집에서 사용). 새 동작(미로그인 → 최초 설정)에 대한 테스트는 Tester 작성 범위

## 리뷰 반영(Phase 6)
- `app/controllers/sessions_controller.rb` `create` 첫 줄에 `Operator.none?` 가드 추가 — 관리자가 없으면 `new_setup_path`로 303 리다이렉트(`new`의 기존 가드와 같은 주석·형식). 리뷰 WARNING 1(관리자 없는 상태에서 POST /session 시 422 재렌더) 해소. F1·SEC-002 유지, rate_limit·나머지 코드 무변경
- 검증: `bin/rubocop` 0위반 · `bin/rails zeitwerk:check` 통과 · `bin/rails test test/controllers/sessions_controller_test.rb` 11 runs 73 assertions 0 failures
