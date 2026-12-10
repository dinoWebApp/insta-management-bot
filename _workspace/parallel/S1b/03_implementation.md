# S1b — 통합 1차-b: 스키마·결선 (2026-12-10)

## 생성 마이그레이션 4개 (모두 ActiveRecord::Migration[8.1])
- `20261210035106_create_operators.rb` — login_id 유일, password_digest, singleton_key 유일(SEC-002)
- `20261210035107_create_instagram_connections.rb` — singleton_key·instagram_account_id 유일(COL/ACC-001), access_token text(SEC-004 암호화 대상), token_last4, 검사·갱신·API 사용량 메타 컬럼
- `20261210035108_create_instagram_connection_checks.rb` — instagram_connection references(null 허용, FK), state, step_account/media/comments, failed_step 등
- `20261210035109_create_bot_settings.rb` — singleton_key 유일, enabled/mode/간격·한도 기본값/blocked_* "[]"/ai_model glm-5.3-flash
- `db/schema.rb` 갱신 완료(db:migrate 성공)

## 결선·공통
- `app/controllers/application_controller.rb`: `include Authentication` — 전 컨트롤러 기본 로그인 요구(SEC-001). allow_browser :modern 유지
- `config/routes.rb`: resource :setup, resource :session, login/logout 별칭, root → sessions#new(임시). 헬퍼 7개(new_setup_path, setup_path, new_session_path, session_path, login_path, logout_path, root_path) 확인
- `app/views/layouts/application.html.erb`: 한국어 레이아웃 — 상단 헤더(로고 링크 + 로그인 시 로그아웃 button_to), 플래시 파셜, max-w-6xl 본문
- `app/views/shared/_flash.html.erb`: 신규 — notice(초록)/alert(빨강), role 속성 포함
- `test/fixtures/operators.yml`: admin 픽스처 — TEST_PASSWORD("password-1234") cost 4 BCrypt
- `config/environments/test.rb`: 중복 `cache_store = :null_store` 한 줄 삭제

## 검증 결과
- db:migrate: 4개 적용 성공 / routes: 헬퍼 7개 + root 출력 확인
- rubocop: 38 files, no offenses / zeitwerk: All is good
- rails test: 0 runs, 0 failures, 0 errors(픽스처 로딩 포함) / tailwindcss:build: 성공
- 스모크: `auth=Operator#0x…`(authenticate 성공, truthy) / `singleton=ok`(RecordNotUnique 방어) / 롤백 후 `operators=0`
- 컨트롤러 결선 로딩: SessionsController·SetupController 로딩 OK. 브리핑의 `before_actions` 확인 API는 Rails 8.1에서 제거되어 대신 zeitwerk+runner 로딩으로 대체 확인

## 2차 파형(A3·A5) 넘길 메모
- 모델은 아직 없음: InstagramConnection·InstagramConnectionCheck·BotSetting 모델을 각 태스크가 생성(Operator는 S1a 산출물로 이미 존재)
- 액세스 토큰 암호화: `active_record.encryption` 키는 S1a가 credentials에 등록 완료 — 모델에서 `encrypts :access_token, deterministic: true` 등으로 선언 필요(SEC-004)
- 검사 기록(InstagramConnectionCheck)의 access_token 컬럼도 암호화 대상
- `log_in_as` 테스트 헬퍼가 session_path를 쓰며 routes 결선 완료로 이제 동작 가능
- root는 임시(sessions#new) — S2 통합에서 대시보드로 교체
