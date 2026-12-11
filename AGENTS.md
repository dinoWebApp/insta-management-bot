# AGENTS.md

이 파일은 ZCode Agent와 인스타 댓글 봇 하네스 서브에이전트가 이 저장소에서 작업할 때 참고할 가이드입니다. 색인과 빠른 참조 역할만 한다. 상세 명세는 `PRD.md`(도메인 단일 소스), 구조 규약은 `ARCHITECTURE_CONVENTION.md`를 따르며, 둘 다 전문을 읽지 말고 필요한 절만 부분 읽기한다.

---

## 프로젝트 개요

- **인스타 댓글 봇(insta-management-bot)**: 인스타그램 전문가 계정 운영자 1인을 위한 댓글 응대 자동화 도구. "댓글 수집 → 계정주인 말투의 대댓글 자동 작성 → 발송 → 대시보드 관리".
- 핵심 가치: 계정주인의 실제 대댓글에서 말투를 학습해 운영자가 직접 쓴 것처럼 답한다. 확실하지 않으면 답하지 않고 '보류'로 넘긴다. 운영자는 언제든 개입해 되돌릴 수 있다.
- 사용자: 운영자(= 계정주인, 1인)만 로그인한다. 방문자는 서비스의 존재를 모르고 계정주인 명의의 공개 대댓글만 받는다.
- 외부 연동: Instagram API with Unified Login(`graph.facebook.com` — 2026-12-10 확인: 새로 만드는 Meta 앱은 Instagram 로그인 방식을 설정할 수 없다, PRD 10.1)과 Z.ai API(Chat Completions, `api.z.ai`). **공식 API만 사용**한다(SEC-006).

시스템 구성 (PRD·아키텍처 규약 기준 목표 구성):

```text
Browser (ERB + Turbo + Stimulus — 데스크톱 우선, 모바일은 확인·승인)
   │  로그인 필수: 대시보드 / 댓글함 / 봇 설정 / 인스타그램 연결   (비로그인: 최초 설정·로그인만)
Rails 단일 앱 (Puma + Thruster)
   ├── 컨트롤러·뷰 — 서버가 HTML을 렌더링
   ├── Active Job (Solid Queue) — 주기 수집 · 연결 확인 · 말투 학습 · 답글 발송
   │     └── 외부 API 호출은 Service 객체 + Job으로만
   │         ├── Instagram API (Unified Login) — 계정·게시글·댓글 조회, 대댓글 등록·삭제
   │         └── Z.ai Chat Completions — 답글 생성 · 말투 프로필 생성
   ├── Solid Cache / Solid Cable
   └── SQLite (storage/)
```

## 기술 스택

- **Ruby 4.0.10**(`.ruby-version`) · **Rails 8.1.4** · Bundler
- DB: SQLite3 — 개발·테스트·운영 공통, 운영은 primary / cache / queue / cable 4분할
- 웹서버 Puma + Thruster · 배포 Kamal 2(`config/deploy.yml`)
- 프론트: ERB + Hotwire(turbo-rails, stimulus-rails) + Tailwind CSS(tailwindcss-rails) + Propshaft + importmap-rails(Node/npm 불필요)
- 캐시/큐/실시간: solid_cache / solid_queue / solid_cable
- 테스트: minitest + fixtures (+ capybara, selenium-webdriver 시스템 테스트)
- 정적 분석: RuboCop(rubocop-rails-omakase) · Brakeman · bundler-audit · `bin/importmap audit`
- 인증(2026-12-10 확정): `has_secure_password`(bcrypt) + 세션 쿠키. `ApplicationController`에서 로그인을 기본 요구하고 최초 설정·로그인만 제외한다(SEC-001). 로그인 시도 제한은 Rails 내장 `rate_limit`(3분 10회, SEC-003)
- 외부 API 클라이언트(2026-12-10 확정): 표준 라이브러리 `Net::HTTP` 기반 Service 객체(`Instagram::Client` · `ZAi::Client`) + 오류 계층. HTTP 클라이언트 젬 미사용, 클라이언트 자체는 재시도하지 않는다(PRD 10.3)
- 테스트 HTTP 스텁(2026-12-10 확정): `webmock` 4 + 전역 `disable_net_connect!` — 테스트에서 외부 API 실호출을 원천 차단한다. **WebMock 4는 `require "webmock/minitest"`(= `WebMock.enable!`)이 있어야 Net::HTTP를 가로챈다**(`test/test_helper.rb`). `bin/rails runner`·콘솔에는 WebMock이 꺼져 있어 그대로 두면 실제 호출이 나간다. 스텁은 `stub_instagram`·`stub_z_ai`(`test/support/external_api_stubs.rb`)로 만든다
- 시간대(2026-12-10 확정): `config.time_zone = "Seoul"` — DB는 UTC로 저장하고 화면은 한국 시간으로 표시한다(DSH-001, PRD 11장)
- 토큰 암호화: Active Record `encrypts` — 키는 credentials에 등록(키 값은 출력·기록 금지), 테스트 환경은 고정 테스트 키
- AI 제공자: Z.ai — 일반 API 키를 환경 변수 `ZAI_API_KEY`로 등록한다. 코딩 플랜 키는 플랜 밖 API 호출에 쓸 수 없다(PRD 10.2)
- 이미지 처리 미사용: Active Storage 첨부·variant를 쓰지 않는다 — `image_processing` 젬을 두지 않고 `config/application.rb`에서 `config.active_storage.variant_processor = :disabled`(2026-12-10, 젬 보안 검사 실패 해소). 이미지 처리가 필요해지면 Gemfile에 `gem "image_processing", "~> 2.3"`와 `gem "ruby-vips"`를 추가하고 이 설정을 제거한다

## 빌드 및 실행 명령어

```bash
bin/setup                 # 의존성 설치 + DB 준비
bin/dev                   # 개발 서버 (Procfile.dev: rails server + tailwindcss:watch)
bin/rails test            # 전체 테스트
bin/rails test test/models/x_test.rb:LINE   # 개별 테스트
bin/rails test:system     # 시스템 테스트(브라우저)
bin/rubocop               # 린트 (0 에러 게이트) · bin/rubocop -A 자동 수정
bin/brakeman              # 보안 정적 분석 (0 경고 게이트)
bin/bundler-audit         # 젬 취약점 점검
bin/rails zeitwerk:check  # 자동 로딩 검증 (파일명 = 상수명)
bin/ci                    # 로컬 CI 전체(config/ci.rb)
bin/kamal deploy          # 프로덕션 배포 — $insta-management-bot-git-deploy 절차 + 사용자 승인 필요
```

품질 게이트(커밋/병합/배포 조건): **RuboCop 0 에러 + Brakeman 0 경고 + 테스트 통과**.

## 데이터베이스

| 환경 | DB | 비고 |
|:---|:---|:---|
| development | `storage/development.sqlite3` | Git 추적 금지 |
| test | `storage/test.sqlite3` | fixtures 기반, 병렬 실행(프로세스). 테스트 프로세스 여러 개를 동시에 돌리지 않는다 |
| production | `storage/production{,_cache,_queue,_cable}.sqlite3` | Docker 볼륨, Solid 3종 전용 DB |

- 마이그레이션은 `bin/rails generate migration`으로 만들고 `db/migrate/`와 `db/schema.rb`를 커밋한다.
- **운영자의 개발 DB(`storage/development.sqlite3`)에 실제 운영자 계정과 실제 인스타그램 연결(암호화된 토큰)이 들어 있다(2026-12-11)**. 하네스 작업에서 개발 DB를 초기화(`db:reset`·`db:drop`·`db:schema:load`·`db:seed:replant`)하거나 행을 지우고 고치지 않는다 — 실제 계정을 다시 연결해야 하므로 필요하면 먼저 사용자에게 확인한다. 개발 DB의 토큰으로 외부 API를 호출하지 않고, 검증은 테스트 환경(가짜 응답)으로만 한다(PRD 12.6).
- 개념 개체(PRD 11장): 운영자 / 인스타그램 연결 / 봇 설정 / 게시글 / 댓글 / 답글. 확정된 저장 구조는 PRD 11.1(1단계: `operators` · `instagram_connections` · `instagram_connection_checks` · `bot_settings`), 나머지는 해당 단계에서 설계한다.
- 무결성 원칙(PRD 11장): Instagram ID는 유일, 댓글 1개에 활성 답글 1개(GEN-011), 거절·삭제·재생성은 삭제가 아닌 이력으로 남긴다.

## 아키텍처

**`ARCHITECTURE_CONVENTION.md`(v1.2.0)가 존재하므로 해당 문서를 우선 참조한다.** 요약:

- MVC 단방향 의존: Controller → (Form/Service, 필요 시만) → Model + Scope. 하위 계층은 상위 계층을 모른다(Model → Service 금지).
- Skinny Controller, Fat Model. 액션은 10줄 이내, 분기 3개 이상이면 Service(`app/services/{도메인}/`, 진입점 `#call`)로 분리한다. Service는 `params`·`request`·`Current`를 받지 않는다.
- 서버가 HTML을 렌더링(ERB). 뷰는 컨트롤러의 `@변수`·헬퍼·파셜만 쓰고 DB 쿼리를 직접 호출하지 않는다.
- Turbo 규약: 폼 실패 `status: :unprocessable_entity`(422), 성공 리다이렉트 `status: :see_other`(303).
- 요청은 동기, 시간이 걸리는 작업과 외부 API 호출은 Active Job으로. Job 인자는 id·스칼라만, Job은 멱등하고 `retry_on`으로 재시도를 제한한다. 운영 환경에서는 잡이 웹 서버(Puma) 프로세스 안에서 돌아서 웹이 재시작되면 잡도 멈춘다(Rails 기본값, `SOLID_QUEUE_IN_PUMA`) — 실행 중에 끊겨도 안전하게 만든다.
- 도메인 = 네임스페이스 + 라우트 블록 단위. 타 도메인은 공개 진입점으로만 호출한다.
- 규모: F1~F9 도메인 수 기준 중규모(§9.2). `services/`·`queries/`·`forms/`는 도입 기준이 될 때만 만든다.

## 핵심 비즈니스 규칙 (도메인별)

모든 규칙은 **PRD.md 19장 Rule ID 체계**로 관리한다. 코드 작성·리뷰·테스트 시 반드시 해당 Rule ID를 인용하고, 원문은 브리핑이 지정한 절만 부분 읽기한다.

| 접두어 | 도메인 | 규칙 요약 (번호는 PRD 19장) |
|:---|:---|:---|
| SEC | 접근·보안 | 001 모든 대시보드 화면 로그인 필수 · 002 관리자는 최초 1회만 생성 · 003 로그인 시도 제한(3분 10회) · 004 토큰·AI 키 암호화 저장, 화면·로그 비노출 · 005 AI 요청에 방문자 아이디 미포함 · 006 공식 API만 사용 |
| ACC | 연결 | 001 전문가 계정 1개 · 002 저장 직후 3단계 검사 통과 시 연결됨 · 003 하루 2회 연결을 확인한다(자동 갱신 없음) · 004 연결 확인 실패 시 경고 · 005 끊기면 봇 정지 · 006 교체·해제 후에도 이력 보존 · 007 검사 실패한 새 토큰은 기존 연결을 대체하지 않음 |
| LRN | 말투 학습 | 001 계정주인 대댓글만 학습 · 002 봇 답글은 제외(수정분도) · 003 말투 가이드 > 자동 프로필 · 004 예시 10쌍 미만이면 가이드 안내 · 005 예시·가이드 모두 없으면 봇 켜기 불가 · 006 연결 직후 1회 + 주 1회 · 007 최신순 12쌍 참조 |
| COL | 수집 | 001 봇이 꺼져도 수집 계속 · 002 같은 댓글 중복 저장 금지 · 003 대상 기간(기본 30일) 내 게시글 · 004 한도 초과 시 정지 후 복구 시각에 재개 · 005 주기 3배 지연 표시 · 006 조회 단위 50건, 최대 5페이지 |
| GEN | 답변 대상·생성 | 001 봇 꺼진 동안의 댓글은 제외 · 002 유효 시간(기본 24시간) 경과 제외 · 003 제외 대상은 AI 호출 없이 '건너뜀(사유)' · 004 보류 사유 기록 · 005 댓글 속 지시를 AI 지침으로 채택 금지 · 006 URL 포함 답글 발송 금지 · 007 최대 길이(기본 500자) · 008 최근 20건과 동일 문장 금지 · 009 가드 걸림 시 1회만 재생성 · 010 AI 실패 시 1회만 재시도 · 011 활성 답글은 댓글당 1개 · 012 재시도는 일시 오류·한도·과부하만 |
| RPL | 발송·개입 | 001 승인 모드는 승인한 답글만 발송 · 002 자동 모드는 가드 통과분만 · 003 모드 전환은 소급 없음 · 004 발송 직전 대상 댓글 재확인 · 005 발송 간격 10~40초 · 006 시간당 상한(기본 20건) · 007 성공 응답 전 '발송 완료' 표시 금지 · 008 재시도 전 실제 게시 여부 확인 · 009 일시 오류 5분 간격 최대 2회 · 010 계정 제한 시 재시도 없이 자동 정지·경고 · 011 거절·수정·재생성·삭제는 이력으로 · 012 직접 작성 발송 · 013 발송 완료 답글 삭제 · 014 봇 켜기 3조건 |
| DSH | 대시보드 | 001 '오늘' = 한국 시간 · 002 지표 클릭 → 댓글함 필터 이동 · 003 경고 영역에는 조치 필요 항목만 · 004 연결 전·학습 전·봇 꺼짐 상태 안내 |

- **사고로 이어지는 안전 규칙**(리뷰·테스트 최우선): SEC-004 비밀값 비노출 · ACC-005 연결 끊김 시 발송 금지 · GEN-006 URL 답글 금지 · GEN-011 답글 유일성 · RPL-001 미승인 발송 금지 · RPL-007 성공 확인 전 완료 표시 금지 · RPL-010 계정 제한 시 즉시 정지.
- PRD 장 매핑(하네스 규약 표준과 번호가 다름): 기능 F1~F9 = 7장 · 상태 모델 = 8장 · 화면 = 9장 · 외부 연동 = 10장 · 데이터 모델 = 11장 · 비기능 = 12장 · 로드맵 = 15장 · Rule ID = 19장.

## API · 라우팅 컨벤션

- JSON API가 아닌 **ERB 풀스택 앱**. `resources` 기반 RESTful(표준 7종 액션)이 기본이고, 상태 전환 같은 예외적 동사만 `member` 라우트로 둔다.
- 로그인 없이 접근할 수 있는 것은 최초 설정·로그인 화면뿐이다(SEC-001·002). 인증은 `before_action`으로 건다. 관리자가 없으면(`Operator.none?`) 로그인이 필요한 화면과 로그인 화면은 최초 설정 화면으로 보낸다(2026-12-11 Batch V — 처음 방문 시 로그인 화면만 보여 막힌 결함 보완).
- 외부 API(Instagram·Z.ai) 호출은 Service 객체(+ Active Job)로만 한다. 컨트롤러·모델·뷰에서 직접 HTTP 호출을 하지 않는다. 재시도는 반드시 상한이 있어야 한다(PRD 10.3).
- 컨트롤러는 잡을 큐에 넣기만 한다(연결 검사 `VerifyConnectionJob`, 연결 확인 `CheckInstagramConnectionJob`). 운영에서는 잡이 Puma 안에서 돌아 재시작에 끊길 수 있으므로, 실행 중이던 작업이 상태를 영구히 점유하지 않게 만든다 — 연결 검사는 10분이 넘도록 '검사 중'이면 `InstagramConnectionCheck.fail_stale_running!`이 실패로 마감한다(화면 조회 시·제출 전·운영 주기 작업).
- 봇 정지(ACC-005)는 `InstagramConnection#recompute_status!` 한 곳에서 걸린다(상태가 `error`일 때 `BotSetting.current.stop!`). 다른 경로에서 봇을 멈추지 않는다.

## 코딩 컨벤션

- **들여쓰기: 스페이스만 사용(탭 금지). Ruby·JavaScript·HTML·ERB는 2칸, 그 외 언어는 4칸** — RuboCop(rubocop-rails-omakase)이 단일 기준이다.
- 네이밍은 `ARCHITECTURE_CONVENTION.md` 5장: 파일 snake_case ↔ 상수명 일치(Zeitwerk), 모델 단수·컨트롤러 복수, `{동사}{목적어}Service` / `{목적}Query` / `{동사}{목적어}Job`, 상수는 `UPPER_SNAKE_CASE` + `freeze`.
- 금지: 뷰에서 DB 쿼리, 컨트롤러에 비즈니스 로직, 사용자 입력에 `raw`/`html_safe`, `lib/`에 비즈니스 로직, 무한 재시도.
- 시크릿은 Rails credentials 또는 ENV로만 다룬다. 코드·로그·커밋·하네스 산출물(`_workspace/`)에 토큰·API 키 값을 적지 않는다(SEC-004).
- 화면 문구는 한국어로 쓰고, 상태는 색상만으로 전달하지 않는다(PRD 12.5).
- **화면(UI) 퍼블리싱은 UI Bowl MCP를 참고한다**(2026-12-10 사용자 지시): 뷰를 만들기 전에 오케스트레이터가 uibowl 도구(`search_ui_patterns`·`search_components` 등)로 같은 종류 화면의 실제 출시 사례를 조회하고, 구성(요소 위치·문구·강조 방식)을 `_workspace/ui/` 문서와 Developer 브리핑으로 전달한다. 데스크톱 우선 웹이라 PC 화면을 먼저 본다. PRD 13장 디자인 가이드가 우선이고 UI Bowl은 참고 자료다.
- 한 파일에 여러 상수를 둘 때(오류 계층 등)는 디렉터리와 같은 이름의 네임스페이스 파일(`app/services/instagram.rb`·`z_ai.rb`)에 둔다 — 파일명과 다른 상수는 지연 로딩(개발·테스트)에서 단독 참조하면 NameError가 난다(2026-12-10 Batch A).
- `resource :x`는 복수형 컨트롤러(`XsController`)에 연결된다. 클래스를 단수형으로 두면 그 화면 전체가 동작하지 않는다(2026-12-10 Batch A 리뷰).
- Instagram API는 `graph.facebook.com`(Instagram API with Unified Login)로 호출하고 계정 식별자는 `GET /me/assigned_instagram_accounts`로 얻는다 — `/me`는 인스타그램 계정이 아니라 시스템 사용자다(PRD 10.1.1). 토큰 갱신 API는 없다(ACC-003). 계정 유형 필드는 없고 코드 10 + 계정 유형 문구로 판정한다. 게시글 `caption`·`media_product_type`은 조회되고 `GET /{계정ID}/media`는 `since`·`until`(유닉스 초)로 기간을 걸 수 있다(2026-12-11 실연결 확인). `GET /debug_token`은 시스템 사용자 토큰으로는 쓸 수 없다. `until`은 Ruby 예약어라 키워드 인자 이름으로 쓸 수 없다 — `Instagram::Client#media_list`는 `since:`·`until_ts:`(유닉스 초)로 받아 API 매개변수 `since`·`until`로 보낸다(2026-12-11 Batch V).
- Z.ai 오류 응답의 `code`는 문자열이다(`"1214"`) — 분류는 `code.to_s`로 비교한다(PRD 10.2). Instagram 오류 `code`는 `to_i`로 정규화한다.
- 화면 폭: 화면이 `<% content_for :container_width, "max-w-3xl" %>`로 정하면 헤더와 본문이 같은 폭을 쓴다(기본 `max-w-6xl`, 로그인 전 화면은 `max-w-sm`). Tailwind 클래스는 뷰·헬퍼에 리터럴 문자열로 둔다(조립하면 빌드에서 누락된다).

## 테스트 전략

- minitest + fixtures. 계층: 모델(검증·도메인) → 통합(컨트롤러·플로우) → 시스템(브라우저 E2E, 필요 시 — `test/system/*_test.rb`를 두면 GitHub CI의 `system-test` 작업이 실행하고 없으면 건너뛴다, 2026-12-11). Job은 Active Job 테스트 헬퍼로 검증한다.
- minitest 6.1에는 `minitest/mock`이 없다 — `require "minitest/mock"`은 LoadError고 `Object#stub`도 없다. 가짜 의존성은 싱글턴 메서드 임시 교체나 가짜 클래스(`test/support/connection_test_data.rb`의 `FakeInstagramClient`)로 만든다(2026-12-10 Batch R).
- **외부 API(Instagram·Z.ai)는 테스트·검증에서 실호출 금지** — 가짜 응답(스텁·픽스처)으로만 대체한다(PRD 12.6). 실제 계정 호출은 운영자가 직접 한다.
- Rule ID별 정상/경계/예외 시나리오를 빠짐없이 작성하고, 테스트에 Rule ID를 주석으로 명시한다.
- 테스트 DB는 SQLite 단일 파일이라 테스트 프로세스를 동시에 돌리면 잠금 오류가 난다. Tester를 병렬로 띄울 때는 직렬화 래퍼(`tmp/rt.sh <명령…>` — 잠금 디렉터리로 한 번에 하나만 실행)로 테스트를 돌리고, 전체 게이트는 오케스트레이터가 직렬로 돌린다.
- 픽스처 파일이 있는 테이블만 테스트마다 비워진다. 행을 테스트에서 직접 만드는 테이블에도 빈 픽스처 파일(`test/fixtures/*.yml`, 주석만)을 둔다. 단일 프로세스 실행 뒤에는 처음 로딩된 픽스처 행이 테스트 DB에 남는다(Rails 표준 동작) — `bin/ci` 마지막 단계의 `db:seed:replant`가 비운다.
- 실행 검증용 서버는 테스트 환경으로 띄운다(`RAILS_ENV=test bin/rails server`). 잡 어댑터가 `:test`라 어떤 요청을 보내도 외부 API가 호출되지 않는다. 운영자의 개발 서버(`bin/dev`, 3000 포트)가 떠 있을 수 있으니 검증 서버는 다른 포트(3100)를 쓰고 개발 서버는 종료하지 않는다. 개발 환경의 잡 어댑터는 `:async`라 `config/recurring.yml` 주기 작업이 돌지 않는다 — 주기 작업은 운영(Solid Queue)에서 확인한다(2026-12-11).

## 하네스: 인스타 댓글 봇 개발 자동화

**목표:** PRD 비즈니스 규칙과 아키텍처 컨벤션을 준수하는 코드의 구현·리뷰·테스트를 자동화한다.

**진입점:** 아래에 해당하는 모든 요청은 오케스트레이터 명령어로 실행한다. 명령어 4종이 `insta-management-bot-orchestrator` 스킬 하나를 공유한다.
- 일반 모드: `/insta_management_bot_orchestrator {요청}` — 메인 GLM-5.4 + 일반 프로필(insta-management-bot-developer/reviewer/tester)
- 절약 모드: `/insta_management_bot_orchestrator_lite {요청}` — 메인 GLM-5.3-Flash + `-lite` 프로필
- 병렬 배치: `/insta_management_bot_orchestrator_parallel {태스크 목록}` / `/insta_management_bot_orchestrator_parallel_lite` — 서로 독립된 여러 작업을 묶어 처리한다. 구현(Phase 3-P)과 테스트 작성(Phase 7-P)만 병렬이고 문서·통합·리뷰·게이트는 직렬이다.
- 대상: 기능 구현, 코드 수정, 리팩터링, 버그 수정, 코드 리뷰, 테스트 작성, 디버깅, 마이그레이션, 외부 연동 구현, 그리고 그 후속 요청(수정·보완·개선·재실행).
- 문서 내용을 단순히 확인하는 질문은 직접 답한다.

**승인 게이트:** 오케스트레이터는 플랜을 요약 보고한 뒤 `AskUserQuestion` 선택 질의(`승인 — 계속 진행` / `수정 요청` / `중단`)로 사용자 승인을 받는다. **승인 선택 전에는 어떤 Developer/Reviewer/Tester 서브에이전트도 호출하지 않고 코드도 수정하지 않는다.** 승인 선택 시 같은 턴에서 재승인 없이 진행하고, 질의가 취소·닫히면 텍스트로 승인을 요청하고 턴을 종료한다.

**배포·커밋:** "git 배포", "커밋", "푸시", "배포", "push", "kamal 배포" 요청 시 `$insta-management-bot-git-deploy` 스킬을 사용한다. 사용자의 명시적 요청 없이는 커밋·푸시·배포를 하지 않는다. 하네스 구성·점검·동기화는 전역 `$harness` 메타 스킬을 사용한다.

**구성 요소:** 명령어 4종 `.zcode/commands/` · 스킬 `.zcode/skills/`(orchestrator, git-deploy) · 서브에이전트 프로필 6개 `.zcode/agents/` · 진행 상태 `.zcode/progress.json` · 산출물 `_workspace/`. 적용 버전과 예외 규칙은 `HARNESS_CONVENTION.md`(v4.2.6).

**변경 이력:**

| 날짜 | 변경 내용 | 대상 | 사유 |
|------|----------|------|------|
| 2026-12-10 | 최초 하네스 구성 — 명령어 4종(병렬 배치 채택), orchestrator·git-deploy 스킬, 프로필 6개 | 전체 | 신규 구축 (HARNESS_CONVENTION v4.2.6 기준) |
| 2026-12-10 | ARCHITECTURE_CONVENTION v1.2.0 반영 — 웹·잡 운영 방식을 Rails 기본값(웹 프로세스 안에서 잡 처리)으로 기준 변경, 구현 시 확정할 사항에서 배포 토폴로지 제거 | AGENTS.md, git-deploy 스킬 | 아키텍처 규약 변경 동기화 |
| 2026-12-10 | 젬 보안 검사(`bin/bundler-audit`) 실패 해소 — 사용하지 않는 `image_processing` 젬 제거(의존 젬 `mini_magick`·`ruby-vips`·`ffi` 함께 제거), Active Storage variant 처리 비활성화 | Gemfile, Gemfile.lock, config/application.rb, AGENTS.md | GHSA-jm85-wxjw-3vv5·GHSA-v99p-m5vm-fqqc(Critical 2건) — Rails 8.1 생성 기본 제약 `~> 1.2`로는 수정판(2.0.3 이상)을 쓸 수 없음 |
| 2026-12-10 | AI 제공자를 OpenAI에서 Z.ai로 변경 — PRD v0.2: 10.2 재작성(기본 모델 `glm-5.3-flash`, JSON 모드, 오류 분류), SEC-006 문구, 17장 #9. 하네스 프로필·스킬·규약 요약의 표현 동기화 | PRD.md, AGENTS.md, `.zcode/agents`·`.zcode/skills`, HARNESS_CONVENTION.md | 사용자 수정 요청 — 코딩 플랜 키는 플랜 밖 API 호출 불가라 일반 API 키를 쓴다 |
| 2026-12-10 | 1단계 구현 계약 반영 — PRD v0.2: 10.1.1 Instagram API 확정(버전 v27.0·엔드포인트·오류 분류), 11.1 저장 구조 4개 표, F1·F2·F9 구현 방식, 8.2 판정, ACC-007·GEN-012 신설, 14장 미검증 사항 #4~#6, 17장 #11. 기술 스택의 미선택 3종(인증·클라이언트·스텁)과 시간대 확정, UI 퍼블리싱 규칙 추가 | PRD.md, AGENTS.md | Batch A Phase 2 문서 현행화 |
| 2026-12-10 | **1단계 기반(Batch A) 구현** — 최초 설정·로그인(F1), 인스타그램 연결(F2: 모델·서비스·잡·화면), Instagram·Z.ai 클라이언트, 봇 설정 모델(데이터 계약). 테스트 165개·공식 CI 통과, 리뷰 2차 BLOCKER 0. 구현 진행 상황 표·다음 배치 힌트 갱신 | app/, config/, db/, test/, AGENTS.md | 병렬 배치 Batch A |
| 2026-12-10 | 구현·검증 중 찾은 결함 수정과 규칙화 — Z.ai 오류 코드가 문자열임을 PRD 10.2에 명시, WebMock 4 활성화(`webmock/minitest`), 스텁 헬퍼 정규식, 끊긴 연결 검사 마감(10.3), 봇 정지 결선 위치(ACC-005), 오류 계층 자동 로딩·컨트롤러 복수형·화면 폭 규칙을 코딩 컨벤션에 추가, 테스트 동시 실행 금지·빈 픽스처 규칙을 테스트 전략에 추가 | app/services/z_ai.rb, app/models/instagram_connection_check.rb, test/test_helper.rb, test/fixtures, PRD.md 10.2, AGENTS.md | 1차 리뷰·오케스트레이터 확인 |
| 2026-12-10 | **Instagram 연결 방식 전환(Batch R) — PRD v0.3 문서 선행**: 새 Meta 앱은 Instagram 로그인 방식을 설정할 수 없어(Meta 공식 가이드 2026-11-11 갱신) Instagram API with Unified Login(`graph.facebook.com`, 권한 `instagram_basic`·`instagram_manage_comments`)으로 10.1·10.1.1·F2·8.2·9.2·9.5·11.1·14~17장을 다시 쓰고 ACC-003·004를 변경(토큰 자동 갱신·만료 임박 상태 제거 → 하루 2회 연결 확인) | PRD.md, AGENTS.md, orchestrator SKILL.md 색인 | 실계정 연결 검증 중 Meta 정책 변경 확인 |
| 2026-12-10 | **Instagram 연결 방식 전환(Batch R) 구현**: `Instagram::Client`를 `graph.facebook.com`(Unified Login)으로 전환(연결된 계정 조회·`account_info(account_id:)`·토큰 갱신 제거·`AccountTypeError`), 연결 검사 3단계를 새 계약으로, 토큰 갱신 서비스·잡을 연결 확인(`CheckConnectionService`·`CheckInstagramConnectionJob`)으로 교체, 마이그레이션(만료·갱신 열 제거·`last_check_*`)·화면·주기 설정 반영. 계정 제한(368)은 검사·확인에서 '오류'로 보고(PRD 8.2·ACC-004 보강). 테스트 185개(863단언)·`bin/ci` 통과, 리뷰 1차 APPROVED(경고 3건 중 2건 수정) | app/, config/, db/, test/, PRD.md, AGENTS.md | 사용자 승인(절약 모드 Full 파이프라인) |
| 2026-12-11 | **1단계 실연결 검증 결과 반영(Batch V) — PRD v0.4 문서 선행**: 실제 계정으로 연결 검사 3단계 통과·'지금 확인' 동작 확인. 14장 미검증 사항 7건 중 5건 확인(포트폴리오 일치·토큰 만료 없음·댓글 권한과 필드 조회·캡션·발급 절차), 캡션을 답글 생성의 게시글 맥락으로 확정(17장 #11), 게시글 `caption`·`media_product_type`·시각 조건 `since`·`until`을 10.1·10.1.1·F4에 반영, F1·9.1에 최초 접속 시 계정 만들기 화면으로 이동 규정, F2·9.5 연결 절차 안내 보강, 16장 체크리스트 3건 체크. AGENTS.md에 개발 DB 보호·개발 서버·주기 작업 규칙 추가 | PRD.md, AGENTS.md, orchestrator SKILL.md 색인 | 운영자 실계정 연결(2026-12-11)과 실사용 중 발견한 최초 접속 결함 |
| 2026-12-11 | **1단계 실연결 검증 결과 반영(Batch V) 구현**: `Instagram::Client` 게시글 필드에 `caption`·`media_product_type` 추가, `media_list`에 시각 조건(`since:`·`until_ts:` — `until`은 Ruby 예약어), 관리자가 없으면 로그인이 필요한 화면과 로그인 화면(`GET`·`POST /session`)은 최초 설정 화면으로 이동, 연결 절차 안내 3·4단계 보강. 테스트 194개(917단언)·게이트 통과, 리뷰 1차 APPROVED(경고 2건 모두 수정) | app/, test/, AGENTS.md | 사용자 승인(절약 프로필 Full 파이프라인) |

## 구현 진행 상황 (로드맵)

PRD.md 15장(v1.0 MVP) 기준. 1단계 기반(Batch A)을 구현했다(2026-12-10, **커밋 완료**). 같은 날 Instagram 연결을 Unified Login으로 전환했다(Batch R, 2026-12-11 **커밋 완료**). 2026-12-11 실제 계정으로 연결을 검증하고 그 결과를 반영했다(Batch V, 2026-12-11 **커밋 완료**). 다음 배치는 2단계(F3 ∥ F4).

| 단계 | 범위 | 완료 기준(PRD) | 상태 |
|:---|:---|:---|:---|
| 1 | 최초 설정·로그인(F1), 인스타그램 연결(F2) | 실제 계정으로 연결 검사 3단계 통과, 연결 정기 확인 동작 확인 | 🟨 구현 완료(Batch A·R·V) — 2026-12-11 실제 계정으로 연결 검사 3단계 통과·'지금 확인' 동작 확인(PRD 14장). 운영 배포 뒤 주기 연결 확인(하루 2회) 남음 |
| 2 | 말투 학습(F3), 댓글 수집(F4) | 과거 대댓글로 말투 프로필 생성, 새 댓글 1분 내외 수집 | ⬜ 미착수 |
| 3 | 답글 생성(F5), 발송(F6) | 가짜 응답으로 전체 흐름 검증, 실제 계정으로 1건 발송 | ⬜ 미착수 |
| 4 | 대시보드(F7), 댓글함(F8), 설정(F9) | 승인 모드로 며칠 운영하며 말투 확인 | ⬜ 미착수 |
| 5 | 운영 전환 | 16장 체크리스트 통과 후 자동 모드 전환 | ⬜ 미착수 |

**1단계 구현 요약(Batch A + Batch R + Batch V, 2026-12-10~11)**

- 인증: `Operator`, `Authentication` concern(기본 로그인 요구), `SessionsController`, `SetupsController`
- 연결: `InstagramConnection`, `InstagramConnectionCheck`, `InstagramConnections::{Verify,Connect,CheckConnection,Disconnect}Service`, `VerifyConnectionJob`, `CheckInstagramConnectionJob`, `InstagramConnectionsController`와 연결 화면. 운영 주기 작업은 연결 확인(하루 2회, 03·15시)과 끊긴 검사 마감(매시)
- 클라이언트: `Instagram::Client`(Instagram API with Unified Login — `graph.facebook.com`), `ZAi::Client`(오류 계층은 `app/services/instagram.rb`·`z_ai.rb`)
- `BotSetting` 모델은 데이터 계약·범위 검증·`stop!`만 둔다. 봇 켜기 3조건(RPL-014)과 설정 화면은 후속 단계
- 라우트: `resource :setup` · `resource :session` · `resource :instagram_connection`(+ `check`). root는 임시로 연결 화면(대시보드는 4단계가 가져간다)
- 연결 상태는 `active`(정상) / `check_failed`(확인 실패) / `error`(오류) 3종이다. 토큰 만료·갱신 시각은 저장하지 않고, 연결 확인 결과만 `last_check_*`에 남긴다(PRD 8.2, 11.1)
- Batch V(2026-12-11 실연결 결과 반영): `Instagram::Client`의 게시글 필드에 캡션·게시물 유형 추가와 목록 조회의 시각 조건(`since:`·`until_ts:` — API 매개변수 `until`), 관리자가 없을 때 최초 설정 화면으로 이동, 연결 절차 안내 보강('테스터 초대' 탭은 대기 중 초대가 있을 때만 표시)
- 검증: 테스트 194개(917단언)·게이트 통과(RuboCop 0·Brakeman 0)·리뷰 BLOCKER 0(Batch A 2차, Batch R·V 1차 APPROVED). 기록은 `_workspace/05_review.md`·`_workspace/08_run_report.md`(Batch V), `_workspace_prev2/`(Batch R), `_workspace_prev/`(Batch A)

**병렬 배치 후보 조합** (힌트용이며, 실행 판정은 언제나 Phase 1-P의 3조건이 우선한다):
- 청크 내 분해 후보: 2단계 F3(말투 학습) ∥ F4(댓글 수집) — F2의 Instagram 연동을 공통 기반으로 쓰고 다루는 데이터가 다르다. API 클라이언트를 함께 수정해야 하면 통합(3-S) 작업으로 분리한다. 4단계 F7(대시보드) ∥ F8(댓글함) ∥ F9(설정) — 기존 도메인을 읽는 화면 3종이라 컨트롤러·뷰 소유권 분리가 쉽다.
- 후보 아님: 1단계는 Batch A에서 완료(F1 → 스키마·결선 → F2 화면 순서라 병렬 분해가 불가했고, 대신 파형 2개 + 통합 2회로 나눴다: 기반(인증·클라이언트) → 통합 → 연결 도메인 ∥ 봇 설정 모델 → 연결 화면 → 통합). 3단계(F6은 F5 산출물을 발송하는 순차 의존).
- 계약 변경 배치는 직렬이다(Batch R, 2026-12-10: Instagram 연결을 Unified Login으로 전환). 문서(2) → 클라이언트·오류 계층(D1) → 연결 도메인·화면(D2) → 테스트 재작성(7) → 게이트(4) → 리뷰(5) → 수정(6) → 시나리오 보강(7). 기존 테스트가 깨지는 계약 변경은 테스트 재작성을 리뷰 앞에 두어(`3 → 7 → 4 → 5 → 6 → 7`) 리뷰가 실제 동작을 검증하게 했다. 소규모 후속 배치(Batch V, 2026-12-11: 실연결 결과 반영 + 결함 수정)도 같은 순서로 직렬 실행(D1 → T1 → 게이트 → R1 → F1 → T2 → 실행 검증)했고 효율적이었다.
- 테스트 작성(7-P)은 파일 소유권별 3분할이 효율적이었다: 클라이언트 ∥ 도메인 모델·서비스·잡 ∥ 컨트롤러·통합. 단 테스트 실행은 직렬화 래퍼로 한 번에 하나만(테스트 전략 참조).
- 공유 파일(병렬 태스크에서 직접 수정 금지 → 통합 3-S에서 단일 처리): 마이그레이션 체인·`db/schema.rb`, `config/routes.rb`, 공통 레이아웃·파셜, `Gemfile`/`Gemfile.lock`, `config/recurring.yml`, `config/locales/ko.yml`, `test/test_helper.rb`·공유 fixture·`test/support/external_api_stubs.rb`.

**구현 시 확정할 사항** (확정되면 이 파일과 PRD에 반영):
- **Unified Login 실연결 확인(1단계 운영자 검증)**: 2026-12-11 실제 계정으로 PRD 14장 7건 중 5건을 확인했다(포트폴리오 일치·토큰 만료 없음·댓글 권한과 필드 조회·캡션·발급 절차). 남은 것은 계정 유형 오류 문구와 계정 없는 토큰의 응답(14장 #3), 숨긴 댓글에 대댓글 등록 시 오류 코드(#6, 3단계 F6), 개발 모드 장기 운영(#7)이다.
- **게시글 캡션(확정, 2026-12-11)**: 실연결에서 `caption`·`media_product_type` 조회와 `GET /{계정ID}/media`의 `since`·`until`(유닉스 초) 적용을 확인했다. 캡션을 답글 생성의 게시글 맥락으로 쓴다(PRD 10.1.1, 17장 #11). `since`는 그 시각 이후·`until`은 이전 글만 돌려주고 경계 포함 여부는 확인하지 못했으니 수집 설계(F4)에서는 하루 여유를 둔다.
- **발송 경로의 연결 상태 가드(3단계 F6)**: 봇 정지는 상태를 다시 판정하는 시점(연결 확인 주기, 하루 2회)에만 걸려, 토큰이 무효가 된 뒤 최대 12시간은 봇이 켜져 있을 수 있다. 발송 직전에 연결의 `computed_status`를 직접 확인하는 가드를 반드시 둔다(ACC-005·RPL-004).
- **대댓글 등록 본문(3단계 F6)**: `Instagram::Client#create_reply`는 지금 `message`를 URL 쿼리로 보낸다. 발송 구현 시 POST 본문 전송으로 바꾸고 테스트와 함께 확인한다.
- **토큰 교체 경합(3단계)**: 연결 확인 잡이 돌던 중 운영자가 토큰을 교체하면 `CheckConnectionService`가 오래된 객체로 저장할 수 있다(창은 수 초). 연결 교체·발송 설계 때 다룬다.
- **Z.ai 추가 오류 코드(3단계 F5)**: 사용량·플랜 한도(1308~1321)·권한 없음(1220)·API 없음(1221·1222)·2차 인증(1005)은 재시도 없이 실패(`ZAi::ResponseError`)다. '한도'를 계정 알림으로 구분해야 하면 그때 분류를 확장한다(PRD 10.2).
- **봇 켜기 3조건(RPL-014)과 LRN-005**: `BotSetting`에 켜기 검증이 아직 없다(의도적). 말투 학습·수집이 들어오는 2단계에서 설계한다.
- **ko.yml 속성명**: `bot_settings` 속성명은 설정 화면(4단계)이 만들어질 때 추가한다.

작업 재개 가이드: `.zcode/progress.json`의 `currentPhase`를 확인한다. `awaiting_approval`이면 플랜(`_workspace/01_plan.md`)을 재요약한 뒤 승인을 기다리고, 그 외에는 해당 Phase부터 재개한다. 세부는 `HARNESS_CONVENTION.md` §8.2.
