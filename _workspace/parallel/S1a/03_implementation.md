# S1a — 통합 1차-a: 인프라 (2026-12-10)

## 변경 파일
- `Gemfile` / `Gemfile.lock`: bcrypt ~3.1.7 활성화(기본 그룹), webmock 4.4.1 추가(test 그룹)
- `config/application.rb`: `config.time_zone = "Seoul"`(DSH-001), `config.i18n.default_locale = :ko`(PRD 12.5)
- `config/credentials.yml.enc`: active_record_encryption 키 3개(primary_key/deterministic_key/key_derivation_salt) 등록 — 출력 없이 EDITOR 래퍼 방식 사용 후 임시 파일 `tmp/add_encryption_keys.rb` 삭제(SEC-004)
- `config/environments/test.rb`: 테스트 전용 고정 암호화 키(공개 가능 값), `cache_store = :memory_store` + `perform_caching = true`(rate_limit용)
- `config/initializers/filter_parameter_logging.rb`: `:access_token, :api_key` 필터 추가(SEC-004)
- `config/locales/ko.yml`: 신규 — 한국어 오류 문구·activerecord 속성명(operator login_id/password 등)·date/time 포맷
- `test/test_helper.rb`: WebMock disable_net_connect!(allow_localhost), test/support 자동 로딩, `TEST_PASSWORD` 상수, `IntegrationTest#log_in_as` 헬퍼(session_path는 S1b에서 정의)
- `test/support/external_api_stubs.rb`: 신규 — `stub_instagram`/`stub_z_ai` 공유 스텁 헬퍼(graph.instagram.com, api.z.ai chat/completions)

## 검증 결과
- `bundle install`: 성공 / `bin/bundler-audit`: No vulnerabilities found
- `bin/rubocop`: 34 files, no offenses / `bin/rails zeitwerk:check`: All is good
- `bin/rails test`: 0 runs, 0 failures, 0 errors
- dev runner: `tz=Seoul locale=ko enc_key=true` / credentials 키 3개 확인(값 미출력)
- RAILS_ENV=test: `enc_key=true cache=ActiveSupport::Cache::MemoryStore`
- bcrypt: 젬 정상 로딩(BCrypt::Password). 인증 E2E 확인은 operators 테이블 미생성으로 불가 — 아래 메모 참조

## S1b 넘길 메모
- operators 테이블 미존재(마이그레이션 S1b 몫) → 마이그레이션 후 `Operator.new(password:).authenticate` 인증 확인 필요
- `test_helper.rb`의 `log_in_as`는 `session_path` 라우트를 S1b에서 정의해야 동작(SessionsController 라우트名 `session` 필요)
- `TEST_PASSWORD = "password-1234"` — operators.yml 픽스처 해시를 이 값으로 생성할 것
- 운영 credentials의 암호화 키는 dev/test와 동일 credentials 파일 공유(production 배포 시 마스터 키 관리 필요)
- ZAI_API_KEY는 등록 안 함(운영자가 직접)
