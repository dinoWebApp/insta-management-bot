# 태스크 A1 — 인증(F1) 구현 기록 (2026-12-10)

## 생성 파일 (6개, 모두 신규)
- `app/models/operator.rb`
- `app/controllers/concerns/authentication.rb`
- `app/controllers/sessions_controller.rb`
- `app/controllers/setup_controller.rb`
- `app/views/sessions/new.html.erb`
- `app/views/setup/new.html.erb`

## 공개/핵심 시그니처
- Operator: `has_secure_password`, `before_validation :normalize_login_id`(strip.downcase), 검증 login_id(presence/uniqueness case_insensitive/3..32)·password(minimum 10, on: :create)
- Authentication concern(private): `require_login`, `current_operator`(메모이제이즈, session[:operator_id]), `logged_in?`, `log_in(operator)`(reset_session → 세션 id → touch last_logged_in_at), `log_out`; helper_method: current_operator, logged_in?
- SessionsController: `new`/`create`/`destroy`, private `normalize_login_id(value)`; rate_limit(to: 10, within: 3.minutes, by: login_id, name: "login-attempts", with: 429 렌더)
- SetupController: `new`/`create`, private `create_operator`, `operator_params`(params.expect)

## 적용 Rule ID
- SEC-001: concern의 before_action :require_login 기본 보호(skip은 본 컨트롤러 2곳만, raise: false)
- SEC-002: SetupController에서 Operator.exists? 가드 + RecordNotUnique rescue(동시 요청 방어), singleton_key DB 제약은 통합 단계 마이그레이션 예정
- SEC-003: Rails rate_limit 3분 10회, 429 + 한국어 안내

## 자체 점검
- `bin/rubocop` 대상 4파일: 0 offenses (params.expect 배열에 공백 규약 적용)
- `ruby -c` rb 4파일: 통과
- ERB 검증: 표준 `erb -x` 1.13.1은 `<%= %> do...end` 블록(ERubi 확장)을 지원하지 않아 실패 → Rails와 동일한 Erubi(1.13.1)로 컴파일 검증, 두 뷰 모두 통과

## 통합 단계 요청
- 라우트 헬퍼 필요: `login_path`(GET/DELETE), `session_path`(POST), `new_session_path`, `new_setup_path`(GET), `setup_path`(POST), `root_path` — 예: `resource :session, only: [:new, :create, :destroy]` + `resource :setup, only: [:new, :create]` + `root "dashboards#show"` 등
- bcrypt 젬 추가, operators 마이그레이션(login_id unique, password_digest, last_logged_in_at, singleton_key default 0 unique)
- ApplicationController에 `include Authentication`, 레이아웃 flash 렌더
- SessionsController#new는 로그인 상태면 `redirect_to root_path` — 루트가 아직 없어 통합 시 루트 라우트 필수

## 미해결 사항
- 없음 (앱 부팅·DB·테스트는 통합 단계에서 검증 예정 — 브리핑 지시)

## 오케스트레이터 리뷰 반영 (2026-12-10, 최소 수정 2건)
- SessionsController: rate_limit에 `only: :create` 추가 — GET /login·DELETE /logout을 횟수에 세지 않도록(SEC-003은 로그인 시도에만 적용)
- Operator: 비밀번호 길이 검증에 `allow_nil: true` 추가 — 빈 비밀번호 시 has_secure_password presence 오류와 중복 표시 방지
- 재검증: bin/rubocop 2파일 0 offenses, ruby -c 통과
