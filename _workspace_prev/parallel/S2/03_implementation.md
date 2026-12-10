# S2 — 통합 2차 구현 문서 (Batch A)

- 작성: 오케스트레이터(통합 단계) · 2026-12-10
- 범위: A3a·A3b 산출물 확인 중 발견한 결함 정리 + 공유 파일 결선(라우트·root·주기 작업·내비·문구) + 화면 빌드·흐름 점검
- 사전 백업: `tmp/backup/pre-batch-A-20261210.tar.gz`

## 1. A3a 확인에서 찾아 고친 것

| # | 문제 | 조치 | 파일 | 근거 |
|:--|:--|:--|:--|:--|
| 1 | 오류 계층이 `instagram/error.rb`·`z_ai/error.rb` 한 파일에 묶여 있어, 지연 로딩(개발·테스트)에서 `Instagram::TransientError`처럼 파일명과 다른 클래스를 **단독 참조하면 NameError**. 개발자는 파일 상단에 `Instagram::Error` 단독 표현식을 넣어 우회했음(로드 순서 의존) | 네임스페이스 파일(`app/services/instagram.rb`·`z_ai.rb`)로 옮겨 Zeitwerk 명시적 네임스페이스로 만들고 우회 코드 2줄 삭제 | `app/services/instagram.rb`, `app/services/z_ai.rb`, `verify_service.rb`, `verify_connection_job.rb` | AGENTS.md 파일명=상수명, `retry_on`·`rescue`의 안정성 |
| 2 | ACC-005(봇 정지) 결선이 없었음(태스크 간 참조를 피하려고 미뤄둠) | `InstagramConnection#recompute_status!`에서 상태가 `error`이면 `BotSetting.current.stop!` — 오류 기록·만료 판정이 모두 이 메서드를 거치므로 한 곳에서 걸림 | `app/models/instagram_connection.rb` | ACC-005, 8.2 |
| 3 | 연결 해제 후 실패한 검사 기록(연결에 묶이지 않은 행)이 남아 다음 화면에 옛 실패 결과가 표시됨. 진행 중인 검사가 해제 뒤에 끝나면 연결이 되살아날 수 있었음 | `DisconnectService`가 봇 정지 → 연결 삭제 → 검사 기록 전부 삭제. `VerifyService`는 연결 생성 직전 `check.reload`로 삭제 여부 확인, 잡은 `RecordNotFound`를 버림 | `disconnect_service.rb`, `verify_service.rb`, `verify_connection_job.rb` | F2 연결 해제, 멱등성 |
| 4 | 재시도 소진 처리가 이미 끝난 검사를 실패로 덮어쓸 수 있었음 | `record_transient_failure`에 `running?` 가드 | `verify_connection_job.rb` | 멱등성 |
| 5 | "지금 갱신 가능 여부" 판정이 서비스 상수와 뷰에서 서로 다른 기준(마지막 시도 시각)으로 나뉘어 안내가 틀릴 수 있었음 | 모델에 `REFRESH_MIN_AGE`·`last_token_issued_at`·`refreshable?`를 두고 서비스·뷰가 같은 기준 사용 | `instagram_connection.rb`, `refresh_token_service.rb`, `_account_info.html.erb` | ACC-003 |

## 2. 공유 파일 결선

| 파일 | 변경 |
|:--|:--|
| `config/routes.rb` | `resource :instagram_connection, only: %i[show create destroy]`, `post "instagram_connection/refresh"` → `refresh_instagram_connection_path`. root를 `instagram_connections#show`로 변경(임시 root가 `sessions#new`이고 로그인 상태의 `new`가 root로 리다이렉트해서 **로그인 사용자에게 무한 순환**이 생기던 문제 해소). 대시보드(F7)는 4단계에서 root를 가져간다 |
| `config/recurring.yml` | 운영 환경에 `refresh_instagram_token`(`RefreshInstagramTokenJob`, 크론 `0 3,15 * * *` = 12시간 간격 하루 2회, ACC-003) 추가 |
| `app/views/layouts/application.html.erb` | 내비에 "인스타그램 연결" 링크(PRD 9.0 고정 항목 중 연결 화면만 연결) |
| `config/locales/ko.yml` | `activerecord.attributes.instagram_connection_check`(액세스 토큰, 토큰 마지막 4자리) 추가 |
| `app/views/instagram_connections/show.html.erb` | 연결된 상태에서 계정 정보·검사 결과를 먼저 두고 토큰 입력 폼(연결 교체)을 아래로 이동 |

## 3. A3b 산출물 확인 결과

- 컨트롤러·헬퍼·뷰 7개가 브리핑 사양과 일치. 통합 요청 없음.
- 토큰 값은 어느 뷰에서도 출력하지 않는다(`password_field`에 value 미지정, 마지막 4자리만 표시) — 점검에서 `IGAAfake` 원문 미검출.

## 4. 검증 결과

| 검증 | 명령 | 결과 |
|:--|:--|:--|
| 자동 로딩(선적재) | `bin/rails zeitwerk:check` (dev·test) | All is good |
| 자동 로딩(지연) | 새 프로세스에서 `Instagram::TransientError`, `ZAi::RateLimitError`, `VerifyConnectionJob` 등 단독 참조 | 7종 모두 OK (수정 전에는 NameError) |
| 린트 | `bin/rubocop` | 49 files, no offenses |
| CSS 빌드 | `bin/rails tailwindcss:build` | 헬퍼 전용 클래스(`ring-green-600`, `bg-amber-50`) 빌드 포함 확인 |
| 기존 테스트 | `bin/rails test` | 0 runs, 0 failures (아직 작성된 테스트 없음 — 7-P에서 추가) |
| 도메인 스모크 | 개발 환경 `bin/rails runner`(롤백, 가짜 클라이언트 주입·`refresh_token` 프로세스 내 스텁) | 통과→연결 생성·토큰 비움 / 실패한 새 토큰은 기존 연결 유지(ACC-007) / 재시도 소진→실패 기록 / 갱신 실패→오류+봇 정지(ACC-005) / 재연결→정상(봇은 꺼진 채) / 해제 시 진행 중 검사가 연결을 되살리지 않음 / 롤백 후 잔여 0 |
| 컨트롤러 흐름 | 테스트 환경 `bin/rails runner`(롤백, WebMock 차단, 잡 어댑터 `:test`) | 미로그인 302→/login · 로그인 303→/ · root 200(연결 전 화면) · 로그인 상태 `/login` 303→/(순환 없음) · 빈 토큰 422 · 제출 303+`VerifyConnectionJob` enqueue · 중복 제출 422 · 검사 중 2초 자동 새로고침·토큰 미노출 · 연결됨 화면(마스킹·해제 확인문) · 지금 갱신 303+`RefreshInstagramTokenJob` enqueue · 해제 303(연결 0·검사 0·봇 정지) · 롤백 후 잔여 0 |
| 테스트 DB | `RAILS_ENV=test bin/rails db:prepare` | 테스트 DB에 스키마 적용(메타데이터 테이블만 있던 상태) |

외부 API(Instagram·Z.ai) 실호출은 없었다. 스모크에 쓴 토큰은 모두 가짜 값이다.

## 5. 남긴 것(후속 단계·배치)

- **운영자 실계정 검증**: 연결 검사 3단계 통과, `caption` 조회 가능 여부(14장 #4), 갱신 성공(실제 `expires_in`) — 실제 계정 호출은 운영자만 한다.
- **운영 환경 확인**: `config/recurring.yml` 반복 작업은 운영(Solid Queue 스케줄러)에서만 돈다. 5단계(운영 전환)에서 갱신 이력이 쌓이는지 확인.
- **세션 쿠키 Secure·force_ssl**: 5단계(운영 전환, HTTPS 뒤)에서 적용.
- **대시보드(F7)**: root와 경고 영역(ACC-004·DSH-003)은 4단계 배치에서 가져간다. 연결 화면의 상태 안내 상자가 그때까지 경고 역할을 대신한다.
- **ko.yml**: `bot_settings` 속성명은 설정 화면(4단계)이 만들어질 때 추가.
- 뷰 렌더 시각 확인(실제 브라우저)은 8단계 실행 검증에서 한다.
