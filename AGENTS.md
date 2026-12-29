# AGENTS.md

이 파일은 ZCode Agent와 인스타 댓글 봇 하네스 서브에이전트가 이 저장소에서 작업할 때 참고할 가이드입니다. 색인과 빠른 참조 역할만 한다. 상세 명세는 `PRD.md`(도메인 단일 소스), 구조 규약은 `ARCHITECTURE_CONVENTION.md`를 따르며, 둘 다 전문을 읽지 말고 필요한 절만 부분 읽기한다.

---

## 프로젝트 개요

- **인스타 댓글 봇(insta-management-bot)**: 인스타그램 전문가 계정 운영자 1인을 위한 댓글 응대 자동화 도구. "댓글 수집 → 계정주인 말투의 대댓글 자동 작성 → 발송 → 대시보드 관리".
- 핵심 가치: 계정주인의 실제 대댓글에서 말투를 학습해 운영자가 직접 쓴 것처럼 답한다. 확실하지 않으면 답하지 않고 '보류'로 넘긴다. 운영자는 언제든 개입해 되돌릴 수 있다.
- 사용자: 운영자(= 계정주인, 1인)만 로그인한다. 방문자는 서비스의 존재를 모르고 계정주인 명의의 공개 대댓글만 받는다.
- 외부 연동: Instagram API with Unified Login(`graph.facebook.com` — 새로 만드는 Meta 앱은 Instagram 로그인 방식을 설정할 수 없다, PRD 10.1)과 Z.ai API(Chat Completions, `api.z.ai`). **공식 API만 사용**한다(SEC-006).

시스템 구성 (PRD·아키텍처 규약 기준 목표 구성):

```text
Browser (ERB + Turbo + Stimulus — 데스크톱 우선, 모바일은 확인·승인)   ← 비로그인: 최초 설정·로그인만
Rails 단일 앱 (Puma + Thruster) — 컨트롤러·뷰가 HTML을 렌더링
   ├── Active Job (Solid Queue) — 주기 수집 · 연결 확인 · 말투 학습 · 답글 발송
   │     └── 외부 API 호출은 Service 객체 + Job으로만: Instagram API (Unified Login) · Z.ai Chat Completions
   ├── Solid Cache / Solid Cable
   └── SQLite (storage/)
```

## 기술 스택

- **Ruby 4.0.10**(`.ruby-version`) · **Rails 8.1.4** · Bundler
- DB: SQLite3 — 개발·테스트·운영 공통, 운영은 primary / cache / queue / cable 4분할
- 웹서버 Puma + Thruster · 배포 Kamal 2(`config/deploy.yml`)
- 프론트: ERB + Hotwire(turbo-rails, stimulus-rails) + Tailwind CSS(tailwindcss-rails) + Propshaft + importmap-rails(Node/npm 불필요) · PWA: 매니페스트(`/manifest.webmanifest`)·서비스 워커(`/sw.js` — 같은 오리진 GET만 캐시, 네비게이션 network-first)·iOS standalone 메타(PRD 13.4)
- 캐시/큐/실시간: solid_cache / solid_queue / solid_cable
- 테스트: minitest + fixtures (+ capybara, selenium-webdriver 시스템 테스트)
- 정적 분석: RuboCop(rubocop-rails-omakase) · Brakeman · bundler-audit · `bin/importmap audit`
- 인증(2026-12-10 확정): `has_secure_password`(bcrypt) + 세션 쿠키. `ApplicationController`에서 로그인을 기본 요구하고 최초 설정·로그인만 제외한다(SEC-001). 로그인 시도 제한은 Rails 내장 `rate_limit`(3분 10회, SEC-003)
- 외부 API 클라이언트(2026-12-10 확정): 표준 라이브러리 `Net::HTTP` 기반 Service 객체(`Instagram::Client` · `ZAi::Client`) + 오류 계층. HTTP 클라이언트 젬 미사용, 클라이언트 자체는 재시도하지 않는다(PRD 10.3)
- 테스트 HTTP 스텁(2026-12-10 확정): `webmock` 4 + 전역 `disable_net_connect!` — 테스트에서 외부 API 실호출을 원천 차단한다. **WebMock 4는 `require "webmock/minitest"`(= `WebMock.enable!`)이 있어야 Net::HTTP를 가로챈다**(`test/test_helper.rb`). `bin/rails runner`·콘솔에는 WebMock이 꺼져 있어 그대로 두면 실제 호출이 나간다. 스텁은 `stub_instagram`·`stub_z_ai`(`test/support/external_api_stubs.rb`)로 만든다
- 시간대(2026-12-10 확정): `config.time_zone = "Seoul"` — DB는 UTC로 저장하고 화면은 한국 시간으로 표시한다(DSH-001, PRD 11장)
- 토큰 암호화: Active Record `encrypts` — 키는 credentials에 등록(키 값은 출력·기록 금지), 테스트 환경은 고정 테스트 키
- AI 제공자: Z.ai — 일반 API 키를 credentials(`z_ai.api_key`)에 등록한다(마스터 키로 암호화·운영은 등록 뒤 재배포 — 환경 변수가 아니다). 코딩 플랜 키는 플랜 밖 API 호출에 쓸 수 없다(PRD 10.2)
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
- **개발 DB(`storage/development.sqlite3`)는 운영자의 실제 계정과 실제 인스타그램 연결(암호화된 토큰)이 들어 있는 DB다.** 하네스 작업에서 개발 DB를 초기화(`db:reset`·`db:drop`·`db:schema:load`·`db:seed:replant`)하거나 행을 지우고 고치지 않는다 — 실제 계정을 다시 연결해야 하므로 필요하면 먼저 사용자에게 확인한다. 개발 DB의 토큰으로 외부 API를 호출하지 않고, 검증은 테스트 환경(가짜 응답)으로만 한다(PRD 12.6). 마이그레이션은 표·열을 추가하는 것만 허용된다.
- **2026-12-11 사고(개발 DB의 실제 행이 환경 미지정 시드 스크립트로 지워짐)는 2026-12-12 복원 완료** — 계정·연결·검사 이력·봇 설정이 사고 직전 상태로 돌아왔다(복호화·행 수·마이그레이션 10건 up 검증). 경과는 `_workspace/08_run_report.md`. 재발 방지: `bin/rails runner`·`db:migrate`는 환경을 지정하지 않으면 개발 DB에서 돈다 — 검증·시드 스크립트는 첫 줄에서 `Rails.env.test?`가 아니면 중단하고, 실행 스크립트는 `RAILS_ENV=test`를 고정한다.
- 개념 개체(PRD 11장): 운영자 / 인스타그램 연결 / 봇 설정 / 게시글 / 댓글 / 답글. 확정된 저장 구조는 PRD 11.1(1단계: `operators` · `instagram_connections` · `instagram_connection_checks` · `bot_settings`)과 11.2(2단계: `instagram_posts` · `instagram_comments` · `collection_states` · `tone_examples` + `bot_settings` 학습 열), 답글은 3단계에서 설계한다. 무결성 원칙: Instagram ID는 유일, 댓글 1개에 활성 답글 1개(GEN-011), 거절·삭제·재생성은 삭제가 아닌 이력으로 남긴다.

## 아키텍처

**`ARCHITECTURE_CONVENTION.md`(v1.2.0)가 존재하므로 해당 문서를 우선 참조한다.** 요약:

- MVC 단방향 의존: Controller → (Form/Service, 필요 시만) → Model + Scope. 하위 계층은 상위 계층을 모른다(Model → Service 금지 — 모델은 서비스 네임스페이스의 상수를 참조하지 않는다).
- Skinny Controller, Fat Model. 액션은 10줄 이내, 분기 3개 이상이면 Service(`app/services/{도메인}/`, 진입점 `#call`)로 분리한다. Service는 `params`·`request`·`Current`를 받지 않는다.
- 서버가 HTML을 렌더링(ERB). 뷰는 컨트롤러의 `@변수`·헬퍼·파셜만 쓰고 DB 쿼리를 직접 호출하지 않는다.
- Turbo 규약: 폼 실패 `status: :unprocessable_entity`(422), 성공 리다이렉트 `status: :see_other`(303).
- 요청은 동기, 시간이 걸리는 작업과 외부 API 호출은 Active Job으로. Job 인자는 id·스칼라만, Job은 멱등하고 `retry_on`으로 재시도를 제한한다. 운영 환경에서는 잡이 웹 서버(Puma) 프로세스 안에서 돌아서 웹이 재시작되면 잡도 멈춘다(Rails 기본값, `SOLID_QUEUE_IN_PUMA`) — 실행 중에 끊겨도 안전하게 만든다.
- 도메인 = 네임스페이스 + 라우트 블록 단위. 타 도메인은 공개 진입점으로만 호출한다. 규모는 F1~F9 도메인 수 기준 중규모(§9.2)이고 `services/`·`queries/`·`forms/`는 도입 기준이 될 때만 만든다.

## 핵심 비즈니스 규칙 (도메인별)

모든 규칙은 **PRD.md 19장 Rule ID 체계**로 관리한다. 코드 작성·리뷰·테스트 시 반드시 해당 Rule ID를 인용하고, 원문은 브리핑이 지정한 절만 부분 읽기한다. PRD 장 매핑(하네스 규약 표준과 번호가 다름): 기능 F1~F9 = 7장 · 상태 모델 = 8장 · 화면 = 9장 · 외부 연동 = 10장 · 데이터 모델 = 11장 · 비기능 = 12장 · 로드맵 = 15장 · Rule ID = 19장.

| 접두어 | 도메인 | 규칙 요약 (번호는 PRD 19장) |
|:---|:---|:---|
| SEC | 접근·보안 | 001 모든 대시보드 화면 로그인 필수 · 002 관리자는 최초 1회만 생성 · 003 로그인 시도 제한(3분 10회) · 004 토큰·AI 키 암호화 저장, 화면·로그 비노출 · 005 AI 요청에 방문자 아이디 미포함(`@멘션`은 `@아이디`로 치환해 전송) · 006 공식 API만 사용 |
| ACC | 연결 | 001 전문가 계정 1개 · 002 저장 직후 3단계 검사 통과 시 연결됨 · 003 하루 2회 연결을 확인한다(자동 갱신 없음) · 004 연결 확인 실패 시 경고 · 005 끊기면 봇 정지 · 006 교체·해제 후에도 이력 보존 · 007 검사 실패한 새 토큰은 기존 연결을 대체하지 않음 |
| LRN | 말투 학습 | 001 계정주인 대댓글만 학습 · 002 봇 답글은 제외(수정분도) · 003 말투 가이드 > 자동 프로필 · 004 예시 10쌍 미만이면 가이드 안내 · 005 예시·가이드 모두 없으면 봇 켜기 불가 · 006 연결 직후 1회 + 주 1회 + 수동 · 007 최신순 12쌍 참조 · 008 프로필 생성 실패 시 예시만 갱신·이전 프로필 유지 · 009 학습 범위는 최근 게시글 30개 |
| COL | 수집 | 001 봇이 꺼져도 수집 계속 · 002 같은 댓글 중복 저장 금지 · 003 대상 기간(기본 30일) 내 게시글 · 004 한도 초과 시 정지 후 복구 시각에 재개 · 005 주기 3배 지연 표시 · 006 게시글·조회 1회당 최상위 댓글 최대 5페이지·주기당 합계 50페이지, 남으면 다음 주기에 이어서 · 007 댓글 수가 안 바뀐 게시글은 매 주기 조회하지 않고 1시간마다 새로고침 · 008 게시글 하나의 실패는 그 게시글만 건너뜀 · 009 일시 오류 3회 연속이면 15분 정지 후 재개·연결 확인 요청 |
| GEN | 답변 대상·생성 | 001 봇 꺼진 동안의 댓글은 제외 · 002 유효 시간(기본 24시간) 경과 제외 · 003 제외 대상은 AI 호출 없이 '건너뜀(사유)' · 004 보류 사유 기록 · 005 댓글 속 지시를 AI 지침으로 채택 금지 · 006 URL 포함 답글 발송 금지 · 007 최대 길이(기본 500자) · 008 최근 20건과 동일 문장 금지 · 009 가드 걸림 시 1회만 재생성 · 010 AI 실패 시 1회만 재시도 · 011 활성 답글은 댓글당 1개 · 012 재시도는 일시 오류·한도·과부하만 |
| RPL | 발송·개입 | 001 승인 모드는 승인한 답글만 발송 · 002 자동 모드는 가드 통과분만 · 003 모드 전환은 소급 없음 · 004 발송 직전 대상 댓글 재확인 · 005 발송 간격 10~40초 · 006 시간당 상한(기본 20건) · 007 성공 응답 전 '발송 완료' 표시 금지 · 008 재시도 전 실제 게시 여부 확인 · 009 일시 오류 5분 간격 최대 2회 · 010 계정 제한 시 재시도 없이 자동 정지·경고 · 011 거절·수정·재생성·삭제는 이력으로 · 012 직접 작성 발송 · 013 발송 완료 답글 삭제 · 014 봇 켜기 3조건 |
| DSH | 대시보드 | 001 '오늘' = 한국 시간 · 002 지표 클릭 → 댓글함 필터 이동 · 003 경고 영역에는 조치 필요 항목만 · 004 연결 전·학습 전·봇 꺼짐 상태 안내 |

- **사고로 이어지는 안전 규칙**(리뷰·테스트 최우선): SEC-004 비밀값 비노출 · ACC-005 연결 끊김 시 발송 금지 · GEN-006 URL 답글 금지 · GEN-011 답글 유일성 · RPL-001 미승인 발송 금지 · RPL-007 성공 확인 전 완료 표시 금지 · RPL-010 계정 제한 시 즉시 정지.

## API · 라우팅 컨벤션

- JSON API가 아닌 **ERB 풀스택 앱**. `resources` 기반 RESTful(표준 7종 액션)이 기본이고, 상태 전환 같은 예외적 동사만 `member` 라우트로 둔다.
- 로그인 없이 접근할 수 있는 것은 최초 설정·로그인 화면뿐이다(SEC-001·002). 인증은 `before_action`으로 건다. 관리자가 없으면(`Operator.none?`) 로그인이 필요한 화면과 로그인 화면은 최초 설정 화면으로 보낸다(2026-12-11 Batch V — 처음 방문 시 로그인 화면만 보여 막힌 결함 보완).
- 외부 API(Instagram·Z.ai) 호출은 Service 객체(+ Active Job)로만 한다. 컨트롤러·모델·뷰에서 직접 HTTP 호출을 하지 않는다. 재시도는 반드시 상한이 있어야 한다(PRD 10.3) — 수집 주기 잡 `CollectCommentsJob`은 재시도하지 않고(다음 주기가 다시 시도, 멈춤·백오프가 상한 — COL-004·COL-009), 말투 학습 잡 `LearnToneJob`은 Z.ai·Instagram 일시 오류만 30초 뒤 1회 재시도한다. 잡이 다른 잡을 큐에 넣는 곳은 두 군데다 — 연결 검사 통과 뒤 `LearnToneJob`(LRN-006), 수집 주기가 연속 실패로 멈출 때 `CheckInstagramConnectionJob`(COL-009). `retry_on`을 건 잡은 마지막 `rescue StandardError` 앞에 재시도 대상 오류를 `raise`로 되던지는 절을 둔다 — 없으면 재시도가 한 번도 일어나지 않는다(2026-12-11 Batch B, `LearnToneJob`).
- 컨트롤러는 잡을 큐에 넣기만 한다(연결 검사 `VerifyConnectionJob`, 연결 확인 `CheckInstagramConnectionJob`, 말투 학습 `LearnToneJob`). 운영에서는 잡이 Puma 안에서 돌아 재시작에 끊길 수 있으므로, 실행 중이던 작업이 상태를 영구히 점유하지 않게 만든다 — 연결 검사는 10분이 넘도록 '검사 중'이면 `InstagramConnectionCheck.fail_stale_running!`이 실패로 마감하고(화면 조회 시·제출 전·운영 주기 작업), 수집은 3분 넘게 실행 중인 잠금을 끊긴 것으로 보고 새 주기가 가져간다(잠금은 자기가 찍은 것만 놓고, 말투 학습도 게시글 하나를 조회하는 동안 같은 잠금을 쓴다).
- 봇 정지(ACC-005)는 `InstagramConnection#recompute_status!` 한 곳에서 걸린다(상태가 `error`일 때 `BotSetting.current.stop!`). 다른 경로에서 봇을 멈추지 않는다 — 수집·학습 중 토큰 무효·계정 제한 오류를 만나면 `mark_broken!`을 호출한다.

## 코딩 컨벤션

- **들여쓰기: 스페이스만 사용(탭 금지). Ruby·JavaScript·HTML·ERB는 2칸, 그 외 언어는 4칸** — RuboCop(rubocop-rails-omakase)이 단일 기준이다.
- 네이밍은 `ARCHITECTURE_CONVENTION.md` 5장: 파일 snake_case ↔ 상수명 일치(Zeitwerk), 모델 단수·컨트롤러 복수, `{동사}{목적어}Service` / `{목적}Query` / `{동사}{목적어}Job`, 상수는 `UPPER_SNAKE_CASE` + `freeze`.
- 금지: 뷰에서 DB 쿼리, 컨트롤러에 비즈니스 로직, 사용자 입력에 `raw`/`html_safe`, `lib/`에 비즈니스 로직, 무한 재시도.
- 시크릿은 Rails credentials 또는 ENV로만 다룬다. 코드·로그·커밋·하네스 산출물(`_workspace/`)에 토큰·API 키 값을 적지 않는다(SEC-004).
- 화면 문구는 한국어로 쓰고, 상태는 색상만으로 전달하지 않는다(PRD 12.5).
- **화면(UI) 퍼블리싱은 UI Bowl MCP를 참고한다**(2026-12-10 사용자 지시): 뷰를 만들기 전에 오케스트레이터가 uibowl 도구(`search_ui_patterns`·`search_components` 등)로 같은 종류 화면의 실제 출시 사례를 조회하고, 구성(요소 위치·문구·강조 방식)을 `_workspace/ui/` 문서와 Developer 브리핑으로 전달한다. 데스크톱 우선 웹이라 PC 화면을 먼저 본다. PRD 13장 디자인 가이드가 우선이고 UI Bowl은 참고 자료다.
- 구현 결함 교훈 — 자동 로딩·라우팅(2026-12-10 Batch A): 한 파일에 여러 상수를 둘 때(오류 계층 등)는 디렉터리와 같은 이름의 네임스페이스 파일(`app/services/instagram.rb`·`comment_collections.rb`·`tone_learnings.rb`)에 둔다 — 파일명과 다른 상수는 지연 로딩에서 단독 참조하면 NameError가 난다. `resource :x`는 복수형 컨트롤러(`XsController`)에 연결되므로 클래스를 단수형으로 두면 그 화면 전체가 동작하지 않는다. **키워드 인자(2026-12-11 Batch B)**: 모델의 시각받는 메서드(`paused?(at:)`·`due?(at:)`·`learning_display_state(at:)` 등)는 키워드 전용이라 위치 인자로 부르면 실행 즉시 `ArgumentError`인데 린트·자동 로딩은 통과한다 — 파형마다 가짜 클라이언트로 스모크를 돌리고 호출부를 검색한다(Batch B에서 4건, 전부 테스트가 없는 파형에서 나왔다).
- Instagram API는 `graph.facebook.com`(Instagram API with Unified Login)로 호출하고 계정 식별자는 `GET /me/assigned_instagram_accounts`로 얻는다 — `/me`는 인스타그램 계정이 아니라 시스템 사용자다(PRD 10.1.1). 토큰 갱신 API는 없다(ACC-003). 계정 유형 필드는 없고 코드 10 + 계정 유형 문구로 판정한다. 게시글 `caption`·`media_product_type`은 조회되고 `GET /{계정ID}/media`는 `since`·`until`(유닉스 초)로 기간을 걸 수 있다(2026-12-11 실연결 확인). `GET /debug_token`은 시스템 사용자 토큰으로는 쓸 수 없다. `until`은 Ruby 예약어라 키워드 인자 이름으로 쓸 수 없다 — `Instagram::Client#media_list`는 `since:`·`until_ts:`(유닉스 초)로 받아 API 매개변수 `since`·`until`로 보낸다(2026-12-11 Batch V). 게시글 `comments_count`에는 대댓글이 포함된다(2026-12-11 문서 확인). 응답의 `paging.next` URL에는 토큰이 들어 있어 호출·저장·로그하지 않고 커서 값만 쓴다(SEC-004).
- Z.ai 오류 응답의 `code`는 문자열이다(`"1214"`) — 분류는 `code.to_s`로 비교한다(PRD 10.2). Instagram 오류 `code`는 `to_i`로 정규화한다.
- 화면 폭: 화면이 `<% content_for :container_width, "max-w-3xl" %>`로 정하면 헤더와 본문이 같은 폭을 쓴다(기본 `max-w-6xl`, 로그인 전 화면은 `max-w-sm`). Tailwind 클래스는 뷰·헬퍼에 리터럴 문자열로 둔다(조립하면 빌드에서 누락된다).
- **댓글 트리와 봇 답글은 다른 표다(2026-12-12 Batch E)**: `InstagramComment#replies`는 **대댓글**(`class_name: "InstagramComment"`, parent_id)이고 봇 답글은 `InstagramReply`(GEN-011 활성 1행+이력)다 — `replies`에서 `status`를 읽으면 런타임 500(대시보드 '오늘 달린 댓글', Batch D 유입 — grep 검증은 잡지 못하고 브라우저 실측에서 발견). 답글 상태는 컨트롤러가 `InstagramReply.where(instagram_comment_id:)`로 읽어 @변수로 전달한다. `distance_of_time_in_words`를 쓰는 화면은 ko.yml의 `datetime.distance_in_words` 블록이 필요하다(없으면 'Translation missing'이 화면에 그대로 표시된다).

## 테스트 전략

- minitest + fixtures. 계층: 모델(검증·도메인) → 통합(컨트롤러·플로우) → 시스템(브라우저 E2E, 필요 시 — `test/system/*_test.rb`를 두면 GitHub CI의 `system-test` 작업이 실행하고 없으면 건너뛴다, 2026-12-11). Job은 Active Job 테스트 헬퍼로 검증한다.
- minitest 6.1에는 `minitest/mock`이 없다 — `require "minitest/mock"`은 LoadError고 `Object#stub`도 없다. 가짜 의존성은 싱글턴 메서드 임시 교체나 가짜 클래스로 만든다 — 연결은 `test/support/connection_test_data.rb`(`FakeInstagramClient`), 수집·학습은 `test/support/collection_test_data.rb`(데이터 빌더·응답 빌더·`FakeCollectionClient`·`FakeZAiClient`)(2026-12-10 Batch R, 2026-12-11 Batch B).
- **외부 API(Instagram·Z.ai)는 테스트·검증에서 실호출 금지** — 가짜 응답(스텁·픽스처)으로만 대체한다(PRD 12.6). 실제 계정 호출은 운영자가 직접 한다.
- Rule ID별 정상/경계/예외 시나리오를 빠짐없이 작성하고, 테스트에 Rule ID를 주석으로 명시한다.
- 테스트 DB는 SQLite 단일 파일이라 테스트 프로세스를 동시에 돌리면 잠금 오류가 난다. Tester를 병렬로 띄울 때는 직렬화 래퍼(`tmp/rt.sh <명령…>` — 잠금 디렉터리로 한 번에 하나만 실행)로 테스트를 돌리고, 전체 게이트는 오케스트레이터가 직렬로 돌린다. 픽스처 파일이 있는 테이블만 테스트마다 비워지므로 행을 테스트에서 직접 만드는 테이블에도 빈 픽스처 파일(`test/fixtures/*.yml`, 주석만)을 둔다. 단일 프로세스 실행 뒤에는 처음 로딩된 픽스처 행이 테스트 DB에 남는다(Rails 표준 동작) — `bin/ci` 마지막 단계의 `db:seed:replant`가 비운다. 실행 검증용 시드(`tmp/seed_phase8.rb`)도 `bin/rails test`가 픽스처 로딩으로 시드 행(operators 등)을 지우므로 **테스트 실행 뒤에 다시 돌려야 한다**(2026-12-12 Batch E 재확인).
- 실행 검증용 서버는 테스트 환경으로 띄운다(`RAILS_ENV=test bin/rails server`). 잡 어댑터가 `:test`라 어떤 요청을 보내도 외부 API가 호출되지 않는다. 운영자의 개발 서버(`bin/dev`, 3000 포트)가 떠 있을 수 있으니 검증 서버는 다른 포트(3100)를 쓰고 개발 서버는 종료하지 않는다. 개발 환경의 잡 어댑터는 `:async`라 `config/recurring.yml` 주기 작업이 돌지 않는다 — 주기 작업은 운영(Solid Queue)에서 확인한다(2026-12-11).

## 하네스: 인스타 댓글 봇 개발 자동화

**목표:** PRD 비즈니스 규칙과 아키텍처 컨벤션을 준수하는 코드의 구현·리뷰·테스트를 자동화한다.

**진입점:** 아래에 해당하는 모든 요청은 오케스트레이터 명령어로 실행한다. 명령어 4종이 `insta-management-bot-orchestrator` 스킬 하나를 공유한다.
- 일반 모드: `/insta_management_bot_orchestrator {요청}` — 메인 GLM-5.4 + 일반 프로필(insta-management-bot-developer/reviewer/tester)
- 절약 모드: `/insta_management_bot_orchestrator_lite {요청}` — 메인 GLM-5.3-Flash + `-lite` 프로필
- 병렬 배치: `/insta_management_bot_orchestrator_parallel {태스크 목록}` / `/insta_management_bot_orchestrator_parallel_lite` — 서로 독립된 여러 작업을 묶어 처리한다. 구현(Phase 3-P)과 테스트 작성(Phase 7-P)만 병렬이고 문서·통합·리뷰·게이트는 직렬이다.
- 대상: 기능 구현, 코드 수정, 리팩터링, 버그 수정, 코드 리뷰, 테스트 작성, 디버깅, 마이그레이션, 외부 연동 구현, 그리고 그 후속 요청(수정·보완·개선·재실행). 문서 내용을 단순히 확인하는 질문은 직접 답한다.

**승인 게이트:** 오케스트레이터는 플랜을 요약 보고한 뒤 `AskUserQuestion` 선택 질의(`승인 — 계속 진행` / `수정 요청` / `중단`)로 사용자 승인을 받는다. **승인 선택 전에는 어떤 Developer/Reviewer/Tester 서브에이전트도 호출하지 않고 코드도 수정하지 않는다.** 승인 선택 시 같은 턴에서 재승인 없이 진행하고, 질의가 취소·닫히면 텍스트로 승인을 요청하고 턴을 종료한다.

**배포·커밋:** "git 배포", "커밋", "푸시", "배포", "push", "kamal 배포" 요청 시 `$insta-management-bot-git-deploy` 스킬을 사용한다. 사용자의 명시적 요청 없이는 커밋·푸시·배포를 하지 않는다. **커밋·푸시는 main 브랜치에서 직접 한다(2026-12-12 사용자 지정 — 기능 브랜치를 따로 만들지 않는다).** 하네스 구성·점검·동기화는 전역 `$harness` 메타 스킬을 사용한다.

**구성 요소:** 명령어 4종 `.zcode/commands/` · 스킬 `.zcode/skills/`(orchestrator, git-deploy) · 서브에이전트 프로필 6개 `.zcode/agents/` · 진행 상태 `.zcode/progress.json` · 산출물 `_workspace/`. 적용 버전과 예외 규칙은 `HARNESS_CONVENTION.md`(v4.2.6).

**변경 이력** (배치별 요약 — 세부 규칙은 위 절에 반영, 기록은 `_workspace_prev*/`):

| 날짜 | 변경 내용 | 대상 | 사유 |
|------|----------|------|------|
| 2026-12-10 | 최초 하네스 구성(명령어 4종·스킬 2개·프로필 6개), ARCHITECTURE_CONVENTION v1.2.0 반영, 젬 보안 검사 해소(`image_processing` 제거) | 전체, Gemfile, config/application.rb | 신규 구축(HARNESS_CONVENTION v4.2.6), GHSA-jm85-wxjw-3vv5·GHSA-v99p-m5vm-fqqc |
| 2026-12-10 | AI 제공자를 OpenAI에서 Z.ai로 변경(일반 API 키)과 1단계 구현 계약 반영 — PRD v0.2(10.1.1·11.1·F1·F2·F9·ACC-007·GEN-012) | PRD.md, AGENTS.md, `.zcode/` | 사용자 수정 요청, Batch A 문서 현행화 |
| 2026-12-10 | **Batch A(1단계 기반) 구현** — F1·F2·Instagram·Z.ai 클라이언트·봇 설정 모델. 구현·리뷰에서 찾은 결함을 규칙화(WebMock 4 활성화, Z.ai 오류 코드 문자열, 끊긴 검사 마감, 봇 정지 결선 위치, 오류 계층 자동 로딩·컨트롤러 복수형·화면 폭) | app/, config/, db/, test/, PRD.md, AGENTS.md | 병렬 배치 Batch A |
| 2026-12-10~11 | **Batch R — Instagram 연결을 Unified Login으로 전환**: PRD v0.3 문서 선행 뒤 클라이언트·연결 검사 3단계·연결 확인(하루 2회)·화면 구현 | PRD.md, app/, config/, db/, test/, AGENTS.md | 실계정 연결 중 Meta 정책 변경 확인(새 앱은 Instagram 로그인 방식 불가) |
| 2026-12-11 | **Batch V — 실연결 결과 반영**: PRD v0.4(게시글 캡션·시각 조건, 최초 접속 결함 수정, 연결 절차 안내). GitHub CI `system-test` 작업 가드(Fast) | PRD.md, app/, test/, .github/, AGENTS.md | 운영자 실계정 연결 결과 |
| 2026-12-11 | **Batch B — 2단계 구현**: PRD v0.5(말투 학습·댓글 수집 계약, 11.2 저장 구조), 마이그레이션 5개·모델 5개·수집·학습 도메인·연결 화면 두 카드·테스트 378개. 구현·테스트·리뷰에서 찾은 결함을 규칙화(키워드 인자 호출, `retry_on` 되던지기, 학습의 게시글 단위 잠금, 스레드 단위 삭제 표시) | PRD.md, app/, config/, db/, test/, AGENTS.md, `_workspace/` | 병렬 배치 Batch B, Phase 8에서 개발 DB 사고 |
| 2026-12-11 | Z.ai API 키 등록 경로를 환경 변수에서 credentials로 이전 — PRD v0.6(10.2), `ZAi::Client`·`ai_key_missing` 안내 문구·테스트 2파일 | app/services/z_ai/, app/services/tone_learnings.rb, test/, PRD.md, AGENTS.md | 서버 전달 비밀을 마스터 키 하나로 단일화(토큰 암호화·AI 키 공용) |
| 2026-12-12 | **Batch D — 4단계 구현(F7 대시보드·F8 댓글함·F9 설정)**: PRD v0.9(F7·F8·F9 구현 방식·9장 확정·11.1 auto_stopped_at), 라우트(root→대시보드·댓글함·설정)·내비 4항목·3개 화면·행 작업 7종·봇 켜기 3조건 검증·테스트 +92개. 리뷰 루프 2회(APPROVED — flash_after 결함·Brakeman 보간·B1 차단 목록 소실 등 14건 해소) | PRD.md, app/, config/, db/, test/, AGENTS.md, `_workspace/` | 병렬 배치 Batch D(커밋 대기 — 요청 시 main에 직접 반영) |
| 2026-12-12 | **Batch C — 3단계 구현(F5 답글 생성·F6 발송)**: PRD v0.8(F5·F6 구현 방식·10.1.1 POST 본문·10.2 답글 생성·11.3 저장 구조), 마이그레이션 1개·`ReplyGenerations`·`ReplyDeliveries` 도메인·잡 체인·테스트 515개. 리뷰 루프 2회(코드 버그 2건·리뷰 지적 14건 해소·재리뷰 APPROVED). 2단계 실계정 확인(14장 #8~#11)·Z.ai 키 credentials 이전(v0.6~0.7) 동일 날 완료 | PRD.md, app/, config/, db/, test/, AGENTS.md, `_workspace/` | 병렬 배치 Batch C(커밋 대기 — 요청 시 main에 직접 반영) |
| 2026-12-12 | **Batch E — 잔여 과제 + 전 화면 UI 리퍼블리싱**: PRD v1.0(13.0), 사이드바·공통 파셜·5개 화면 리퍼블리싱(UI Bowl 참조), R-2 posting 임대 CAS·CSRF 통합 테스트. Phase 8에서 결함 2건 수정(ko.yml distance_in_words 누락·대시보드 대댓글 500). 기록 `_workspace_prev7/` | PRD.md, app/, config/, test/, `_workspace_prev7/` | 병렬 배치 Batch E |
| 2026-12-12 | **배포·PWA 배치**: 운영 배포(서버 규약 세팅·`insta-bot-poc.veloloop.kr`·SQLite 백업 크론 04:15 KST) + 모바일 오버플로 수정(카드 overflow-hidden·select 인자 버그) + '@아이디' 미복원 결함 수정(SEC-005 복원) + 백로그 답장 설정(GEN-001·002 조건부 예외 — 끔→켬 시 건너뜁 기록 소거 재평가) + 답글 수정 확대(RPL-011 — hold·failed·rejected·deleted) + 세션 30일 유지 + **PWA**(매니페스트·SW `/sw.js`·아이콘·iOS 메타 — PRD 13.4). 리뷰 APPROVED(644 runs) | PRD.md, app/, config/, public/, test/, AGENTS.md | 절약 모드 배치(운영 피드백 반영) |
| 2026-12-13 | **Batch F — 운영 피드백 반영**: 답글 다양성(온도 0.9·'최근 보낸 답글' 섹션 — GEN-008 사전 회피 보조)·학습 오타 교정 지시·대시보드 승인 대기 함 바로 수정(RPL-011)·댓글함 모바일 버튼·답글 셀 nowrap/min-w(스와이프 뷰). 리뷰 APPROVED — 650 runs | PRD.md, app/, test/, AGENTS.md | 절약 모드 Batch F(운영 실측) |
| 2026-12-13 | **댓글함 모바일 카드 뷰**: 좁은 화면(<md)에서 7열 테이블 대신 카드 목록 — 가로 스크롤 없이 수정·승인(9.3 반응형). 배지 톤 헬퍼 추출(INBOX_BADGE_TONES)·break-words. 리뷰 APPROVED — 651 runs | PRD.md, app/, test/ | 절약 모드 Standard(운영 실측) |
| 2026-12-13 | **재생성 회피 목록**: '다시 생성' 시 같은 댓글의 직전 시도 문구(행 text·text_history·'(생성 실패)' 제외·최근 8건·중복 제거)를 '이미 시도한 문구' 섹션으로 전달 — 다시 생성해도 같은 마무리 이모지가 반복되던 운영 실측 해소(10.2 지시 ④). 직전 문구엔 복원된 실제 멘션이 있어 `masked()` 경유 필수(SEC-005). 리뷰 APPROVED — 656 runs | PRD.md, app/services/reply_generations/, test/ | 절약 모드 Standard(운영 실측) |
| 2026-12-13 | **운영 피드백 3건 — 이모지 맥락·PWA 시작 복원·대시보드 부분 갱신**: ① 프롬프트에 이모지·내용 정합 지시(고기파티에 만두 이모지 실측 — 10.2 ⑤) ② SW가 `last_path`(IndexedDB)로 `/` 요청을 복원 — iOS PWA 재시작 시 start_url 리셋 우회, **referrer 기반 가드**(같은 오리진 문서가 referrer면 통과 — sec-fetch-site는 임베디드에서 미전송 실측) ③ 대시보드 meta refresh(전체 새로고침) 제거 → turbo-frame + Stimulus `dashboard_refresh_controller`(60초·hidden 가드) — 프레임 내부 링크·폼에 `turbo_frame: "_top"` 11건. **`html data-turbo="false"`** — Turbo Drive 끔(visit 실패 실측·앱이 Drive 미사용), Frame·Stimulus는 별개 동작. 4차 회귀 실측 교훈: `stimulus:manifest:update`는 index.js를 상대 import로 덮어써 모듈 체인(Turbo까지) 꺼뜨림 — 재실행 금지, Turbo `refresh` 속성은 morph 전용(초 스케줄러 없음). 리뷰 루프 2회(1차 CHANGES_REQUESTED BLOCKER 1·CRITICAL 2 → 재리뷰 APPROVED) + Phase 8 브라우저 실측 4차 회귀 — 657 runs | PRD.md, app/(services·javascript·views), public/sw.js, test/ | 절약 모드 Standard(운영 실측) |
| 2026-12-13 | **운영 장애·불편 4건 — 대시보드 빔·승인 함 정리·스크롤·confirm**: ① **대시보드 내용 소실**(iOS Safari에서 프레임 fetch referrer 공란 → SW 복원 302 → 프레임 빔): 프레임 내용 경로를 별도 주소 `GET /dashboard_live`(같은 dashboards#show — 컨트롤러 무변경)로 분리해 SW 복원 대상과 원천 분리 + SW에 **Turbo-Frame 헤더 가드**(프레임 요청 절대 복원 금지 — 이중 방어) ② 승인 대기 함·"승인하고 발송"에서 **운영자가 직접 대댓글 단 댓글 제외**(bot_pending_replies — where.not+select 서브쿼리·parent_id nil 제거; 발송 안전은 RPL-004 직전 확인 유지, 댓글함 pending_approval 탭은 기존부터 같은 제외라 카운트 정합) ③ 승인 후 스크롤 최상단: 제출 시 sessionStorage 저장·pageshow 복원(공용 JS) ④ confirm 불안정: `turbo_confirm`은 Drive 인터셉트 기능이라 Drive off에서 미동작 → submit capture 핸들러(Drive 무관 — **event.submitter와 form 양쪽 속성 지원** — 직접 작성 발송 3폼은 버튼 속성). 리뷰 APPROVED(WARNING 1 우선 반영: submitter 지원) + Phase 8 실측 전 항목 통과 — 660 runs | PRD.md, config/routes.rb, app/(controllers·views·javascript), public/sw.js, test/ | 절약 모드 Standard(운영 실측) |
| 2026-12-13 | **대시보드 빔 2차 — 프레임 방어적 재설계**: 운영 재실측 "초반에 보였다가 사라짐"(iOS Safari에서 프레임 src 자동 로드/reload 실패 시 Turbo가 프레임 교체·비움 — IAB 재현 불가) → **프레임 src 제거**(서버 렌더 콘텐츠가 영구 유지)+**Stimulus가 60초마다 `/dashboard_live`를 직접 fetch해 내용만 교체**(DOMParser·innerHTML — 실패·302·파싱 오류 모두 무시해 기존 화면 유지가 코드상 보장, SW와 완전 무관 — 일반 fetch는 SW 미개입)+**상호작용 가드**(프레임 안 포커스·details[open]면 틱 스킵 — 수정 초안 소실 방지 RPL-011). 리뷰 APPROVED(세션 만료 이중 방어·XSS 무위험·컨트롤러 생존·CSRF 정합) + 실측(src 없음·fetch 교체·실패 유지·가드) 전 통과 — 660 runs. 검증 함정: test 서버의 옛 ERB 템플릿 캐시(소스 수정 후에도 옛 렌더 — 재시작으로 해소) | PRD.md, app/(javascript·views), test/ | 절약 모드 Standard(운영 실측) |
| 2026-12-13 | **음식 이모지 결정적 규칙**: 운영 지시(생성 문구에 음식 단어가 있으면 해당 음식 이모지 확정 적용 — 승인 대기 2건 모두 ❤️🤲 마무리 반복 실측) → `GenerateReplyService`에 **FOOD_EMOJI_RULES**(13규칙 우선순위 사전 — 파스타→🍝·우삼겹·고기·미트볼→🥩·피자→🍕·면류→🍜·초밥→🍣·빵→🍞·디저트→🍰·커피→☕·범주→🍴)+**apply_food_emoji_rule**(restore 후·가드 전 적용 — 이미 있으면 무변경·없으면 마지막 이모지(ZWJ 시퀀스 전체·FE0F 포함)를 음식 이모지로 교체·없으면 공백+추가 — 이모지 추가로 인한 길이 초과는 기존 GEN-007 가드 흐름 처리). 리뷰 APPROVED(보정이 가드 대상 정합·멱등·"기고" 오탐 없음·FE0F 처리) + 보강("촌" 키워드 제거·ZWJ 전체 교체 확장·회귀 테스트 2건) — 667 runs | PRD.md, app/services/reply_generations/, test/ | 절약 모드 Standard(운영 실측) |
| 2026-12-13 | **오타 교정 사전 후처리**: 운영 실측("맛의 균형"→"매의 균형" 생성·학습 예시 "~니더" 오타가 "~니더니더" 반복 — soft 지시 한계. 운영자 확인: 니더→네요) → `GenerateReplyService`에 **TYPO_CORRECTIONS**(니더→네요·매의→맛의 — 운영 실측 축적 시 확장)+**apply_typo_corrections**(gsub — 결정적·멱등)을 보정 체인에 삽입: 멘션 복원(SEC-005)→오타 교정→음식 이모지→가드 — 교정된 최종 문구가 가드·저장·발송 대상. 리뷰 APPROVED(연쇄 치환 없음·멱등·길이 불변·방문자 원문 데이터 무변경 — 운영자 명의 공개 문구라 바른 표현 적용 적절·WARNING 2는 운영 관찰: "~니더라" 형태 실측 시 사전 확장 또는 negative lookahead, "매의 눈" 오탐은 음식점 맥락 수용) — 671 runs | PRD.md, app/services/reply_generations/, test/ | 절약 모드 Standard(운영 실측) |
| 2026-12-13 | **역할 혼동 방지 + 방문자 오타 재현 방지(Fast)**: 운영 재실측 — 방문자가 "두 가지 다 맞도리니 **기대하서도** 좋습니다"(방문자 입장 표현)라고 한 것을 AI가 **운영자 답글로 그대로 복사**("눈으로도 먼저 맛 보게 차려 봤어요"도 운영자는 이미 만들어 올린 사람이라 어색) → 시스템 프롬프트에 **역할 명확화 지시**("너는 음식을 만들어 올린 운영자·방문자는 먹는 사람 — 방문자 입장의 말을 운영자 답글로 옮겨 쓰면 역할이 뒤집힌다")·**방문자 댓글의 오타·맞춤법 오류도 따라 쓰지 않는다**(기존 지시는 학습 예시 오타만 커버)+TYPO_CORRECTIONS에 **기대하서도→기대하셔도·하서→하셔** 추가. RuboCop 0·스코프 68 runs 253 assertions 0 failures·전체 688 runs 0 failures | PRD.md, app/services/reply_generations/, test/ | 절약 모드 Fast(운영 실측) |
| 2026-12-13 | **죵 교정 + "드셔주셔서" 방지 지시(Fast)**: 운영 재실측 — "~죠" 어미에 ㅇ 붙은 "맛있었죵·했죵" 생성("~니당·용"은 자연스럽지만 "죵"은 어색)·사진만 보고 반응한 방문자에게 **"맛있게 드셔주셔서 감사합니다"**(이미 먹은 것으로 가정) 생성 → TYPO_CORRECTIONS에 **죵→죠** 추가·시스템 프롬프트에 "방문자는 아직 음식을 먹지 않았다(사진 보고 반응) — 먹은 것으로 가정한 표현 금지·사진 상황에 맞게 답한다" 지시 추가. 진단 참고: 12-14 04:00 주기 학습(매주 월요일)이 kamal 배포의 컨테이너 종료(SIGTERM)와 겹쳐 running 잔존("학습이 중단되었습니다" 표시) — claim_learning! 10분 선점으로 다음 실행 시 자동 재학습·운영자 "다시 학습" 클릭으로 즉시 해소 | PRD.md, app/services/reply_generations/, test/ | 절약 모드 Fast(운영 실측) |
| 2026-12-13 | **역할 혼동 방지 + 방문자 오타 재현 방지(Fast)**: 운영 재실측 — 방문자가 "두 가지 다 맞도리니 **기대하서도** 좋습니다"(방문자 입장 표현)라고 한 것을 AI가 **운영자 답글로 그대로 복사**("눈으로도 먼저 맛 보게 차려 봤어요"도 운영자는 이미 만들어 올린 사람이라 어색) → 시스템 프롬프트에 **역할 명확화 지시**("너는 음식을 만들어 올린 운영자·방문자는 먹는 사람 — 방문자 입장의 말을 운영자 답글로 옮겨 쓰면 역할이 뒤집힌다")·**방문자 댓글의 오타·맞춤법 오류도 따라 쓰지 않는다**(기존 지시는 학습 예시 오타만 커버)+TYPO_CORRECTIONS에 **기대하서도→기대하셔도·하서→하셔** 추가. RuboCop 0·스코프 68 runs 253 assertions 0 failures·전체 688 runs 0 failures | PRD.md, app/services/reply_generations/, test/ | 절약 모드 Fast(운영 실측) |
| 2026-12-13 | **CI 안정성+승인 대기 카드 정합+톤·토큰 강화(5건 묶음)**: CI 실패 2건+운영 실측 3건 — ① test_helper에 **전역 더미 z_ai.api_key**(`||=`·@options 재구성 — CI 키 없는 환경에서 잡 테스트의 ZAi::Client.new 초기화 ConfigurationError 해소. WebMock이 HTTP 가로챔) ② create_post!·create_comment! 식별자에 **SecureRandom.hex(4) 접미사**(시퀀스 유니크 충돌 간헐 RecordInvalid 해소) ③ **pending_now에 운영자 대댓글 제외**(bot_pending_replies와 SQL 동치 — 승인 대기 카드 3 vs 함 2 정합, 9.2·RPL-001) ④ 시스템 프롬프트에 **짧고 담백하게(1~2문장·과장된 칭찬·아부 금지)** 지시(high 상향 부작용 — 길고 아부성 답글 실측) ⑤ **MAX_TOKENS 3000→5000**(high 사고 토큰이 3000도 초과 — ResponseError 재실측). 리뷰 APPROVED(WARNING 0 — 전역 더미 키 `||=`·명시 세팅 테스트 무충돌·SQL 동치·5,000은 PROFILE_MAX_TOKENS=4,000과 상수 분리) — 688 runs. 이관: regenerate_reply_service_test 단독 로드 NameError(기존 구조·후속 정리 권장) | PRD.md, app/(queries·services), test/ | 절약 모드 Standard(운영·CI 실측) |
| 2026-12-13 | **운영 실측 4건+보강(Standard)**: ① **GenerateRepliesJob 경합 방어** — 운영자 "다시 생성"과 자동 생성이 같은 댓글에 충돌하면 RecordNotUnique 예외가 루프를 타고 올라가 **잡 전체가 중단 → 그 배치의 나머지 댓글 생성 누락**(2026-12-16 운영 로그 실측) → call 루프 내부에 begin/rescue RecordNotUnique(그 댓글만 skipped·나머지 계속) ② **Instagram::Client log_failure 추가** — 연결 확인 실패 2회(03:13·11:33)의 원인(last_check_code="" — 실패 상세 부재) 파악용, 실패 경로 3종(타임아웃·non-2xx·non-JSON)에 http_status·클래스명/code warn 기록(body·토큰·아이디 미출력 — SEC-004) ③ TYPO_CORRECTIONS에 **드세요용→드세요·안되용→안돼요** ④ 프롬프트 2문장(방문자 표현 인용·어미 재사용 금지/"저희" 복수·문어체 금지) ⑤ log_request 미사용 코드화 제거(리뷰 WARNING)·PRD 사전 목록 갱신(리뷰 WARNING). 리뷰 APPROVED(WARNING 2 모두 반영·경합 테스트는 exists? 싱글턴 임시 스텁으로 실제 경합 창 재현) — 693 runs. 이관: regenerate_reply_service_test 단독 로드 NameError(후속 정리)·SSL 등 TRANSIENT 밖 예외는 로그 없이 전파(빈도 낮아 현 커버리지 충분) | PRD.md, app/(queries·services), test/ | 절약 모드 Standard(운영·CI 실측) |
| 2026-12-13 | **MAX_TOKENS 3000 상향(Fast)**: 배포 직후 운영 실측 — 답글 생성이 "생성 실패: ResponseError"로 실패·재시도도 동일(리뷰 WARNING이 정확히 예측: reasoning high의 사고 토큰이 1000 한도를 채워 응답 잘림/형식 오류). MAX_TOKENS 1000→**3000**(상한일 뿐 실제 소모분만 과금 — 실패 재시도 낭비 감소)·PRD 10.2·19장 요약 갱신·테스트 단언 갱신. RuboCop 0·스코프 65 runs 237 assertions 0 failures | PRD.md, app/services/reply_generations/, test/ | 절약 모드 Fast(운영 실측) |
| 2026-12-13 | **교정 사전 확장+되풀이 방지 지시 구체화(Fast)**: 운영 재실측 — "다 비워버렸답니더"가 "니더" 치환으로 "다 비워버렸답네요" 비문·"다 비워버렸답니에요" 비문·봇이 방문자 문장("고생 얘기해주시니 힘이 나네요")을 그대로 복사 → TYPO_CORRECTIONS에 **답니에요→답니다·답니더→답니다** 추가(긴 키워드 우선 순서 — "니더"보다 앞)·시스템 프롬프트 되풀이 금지 지시를 **운영 케이스 예시로 구체화**("고생 얘기해주시니…" 복사 금지·나쁜 예/좋은 예 명시 — high 추론에서도 나온 것이라 지시 구체화가 해법). RuboCop 0·스코프 67 runs 243 assertions 0 failures | PRD.md, app/services/reply_generations/, test/ | 절약 모드 Fast(운영 실측) |
| 2026-12-13 | **다시 생성 비동기화(504 해소)**: 운영 장애 — "다시 생성" 클릭 시 Cloudflare **504**(reasoning high 생성이 100초를 넘기는데 regenerate가 동기 요청 안에서 Z.ai 응답(read_timeout 120초)을 대기). → 신규 **RegenerateReplyJob**(reply_id 인자·RegenerateReplyService 무변경 재사용·결과 로그 — GEN-010 재시도는 서비스 내, 잡 재시도 없음)+regenerate 액션 비동기화(재생성 불가 상태 즉시 거절·큐잉 후 "1분 내외…새로고침하면 표시" 안내). Solid Queue in Puma로 잡이 504와 무관하게 완료. 리뷰 APPROVED(경합 3중 방어·SEC-004 로그 최소) + WARNING 2 운영 관찰 이관(무행 종료 시 재클릭 유도 문구·Solid Queue 실패 잡 모니터링 백로그) — 680 runs(간헐 플레이크 1 errors는 재실행 소멸) | PRD.md, app/(jobs·controllers), test/ | 절약 모드 Standard(운영 실측) |
| 2026-12-13 | **지표 조치 대기 기준 개선**: 운영 재실측 — 실패·보류 답글을 발송 완료해도 대시보드 "실패 6·보류 10"이 남음(교체 이력 행(RPL-011)까지 조치 대기 수로 집계 — 실패 카드: 오늘 failed+updated_at·보류 카드: 전체 hold·실패 경고: 오늘 failed) → **TodayMetricsQuery·WarningsQuery에 SUPERSEDED_BY_NEWER_REPLY 상수**(같은 댓글에 id가 크고 posted·pending인 답글 존재 시 제외 — 파라미터 없는 상관 서브쿼리 문자열 상수·지표와 경고 단일 정의)로 hold_now·failed_today·실패 경고 정합 적용. 승인 대기는 활성 1행(GEN-011)이라 무필터·posting 과도 상태 미제외는 PRD 문구와 일치하는 허용 오차. 댓글함 목록은 이력 전체(역할 분리 PRD 명시). 리뷰 APPROVED(WARNING 0·SQLite 실행 확인·회귀 없음) — 686 runs | PRD.md, app/queries/dashboards/, test/ | 절약 모드 Standard(운영 실측) |
| 2026-12-16 | **ㅎㅎ 자제 + 댓글함 일괄 승인(Standard)**: 운영 실측 2건 — ① 생성 답글 "ㅎㅎ" 남발 → 프롬프트 지시(답글 하나에 한 번·반복 금지)+**apply_laughter_cap_rule**(gsub(/ㅎ{3,}/, "ㅎㅎ") — 결정적·멱등, 체인: 오타 교정→ㅎ 축소→멘션 복원→음식 이모지→가드 — "ㅎㅎ" 1~2개는 유지해 운영자 말투 보존) ② 댓글함 일괄 승인(9.3 — 대시보드 전체 승인과 별개, **현재 필터 조건(기간·게시글·검색)에 맞는 승인 대기만**) → `CommentInboxes::ApproveAllService`(상태 강제 pending_approval·approved_at nil 한정·건당 ApproveReplyService 재검증·InboxQuery `comments_for_status` 공개 진입점으로 필터 단일 정의)+`app/services/comment_inboxes.rb` 네임스페이스 파일+라우트 1줄+버튼(승인 대기 탭 && total>0에서만). **리뷰 1차 CHANGES_REQUESTED — CRITICAL: button_to는 페이지 query를 비상속하므로 버튼 경로가 필터를 안 실으면 계정 전체가 승인됨** → `approve_all_comment_inbox_path(@filter_params.to_unsafe_h.except("page"))`(to_unsafe_h는 문자열 키)로 해소+전달 경로 통합 테스트(게시글 A만 승인·B nil). 2차 APPROVED — 710 runs 0 failures·RuboCop 0·Brakeman 0. 이관: SendRepliesJob 건당+마감 중복 큐잉 정리(멱등이라 무해)·pending_approval 탭의 auto 모드 pending 포함(안전 방향 관찰) | PRD.md, app/(services·queries·controllers·views), config/routes.rb, test/, `_workspace/` | 절약 모드 Standard(운영 실측) |
| 2026-12-28 | **답방 도우미(목록만·Standard)**: 답방(내 게시글에 댓글 단 계정 방문 → 그 계정에 댓글) 지원 요청 — **공식 API 경계 확인: 자동 답방 불가**(상대 게시물 조회 business_discovery는 Facebook Login 방식 전용 — 이 앱은 Instagram Login·PRD 10.1.1 전환 불가 / 상대 게시물 댓글 생성 엔드포인트 없음 / 상대 게시물 댓글 목록 미제공 / 남 게시물에 내가 단 댓글 읽기 불가). 사용자 확정: 목록만(문구 초안 생성 제외)·계정당 1행·**새 댓글 시 자동 재대기**(reciprocated_at < 마지막 댓글 시각)·표시 기준 최근 30일(COL-003 동일 — 데이터는 이력 유지, 화면에서만 자동 사라짐)·완료 섹션 접힘. 구현: `reciprocal_visits` 표(마이그레이션 1 — username 유니크·reciprocated_at, 완료 누른 계정만 행)·`ReciprocalVisit`(mark_done! upsert 멱등·remove!)·`ReciprocalVisits::AccountsQuery`(top_level·owner·빈 username·삭제분 제외 — created_at 수집 시각 기준·Ruby 그룹핑(SQLite group+join 회피·30일 창 상한)·pending 먼저 최신순)·답방 화면(사이드바 신규·프로필 링크 u() 인코딩·[답방 완료]/[완료 해제] — username은 **POST 본문 파라미터**(URL 세그먼트는 닷(.)을 format으로 잘라냄)·빈 화면 문구)·대시보드 "답방 대기 N명" 카드(0명 미표시·DSH-002). **외부 API 호출 0**(SEC-006 제약 회피 — 기존 수집 데이터만). 리뷰 APPROVED(WARNING 3 — ①빈 username 유령 행·②삭제분 마지막 댓글 표시는 즉시 반영(where.not username [nil,""]+visible)·③dashboards#show 성장은 이관). 구현 자체 해소 4건(Struct 메서드·setup 무조건 로그인이 SEC-001 테스트 무력화·travel 후 from_now 기대값·params.require 400). 이관: 개발 DB 마이그레이션 미반영(운영자 db:migrate 또는 배포 절차)·dashboards#show 지표 Query 추출. 30일 경계 테스트는 travel_to 시계 고정 — 741 runs 0 failures·RuboCop 0·Brakeman 0 | PRD.md, db/migrate/, app/(models·queries·controllers·views), config/routes.rb, test/, `_workspace/` | 절약 모드 Standard(사용자 요청 — 수동 답방 지원) |
| 2026-12-29 | **게시글 생성(F10·병렬 배치 Full)**: "사진+사진 설명 → 기존 게시글 말투로 캡션 초안 → 수정 → 승인 시 캐러셀 발행" — **Instagram Login 방식 콘텐츠 발행 공식 지원 확인**(캐러셀 3단계: 자식 컨테이너 `is_carousel_item=true` → `media_type=CAROUSEL` → FINISHED 폴링(5초×24) → `media_publish`·JPEG만·공개 URL 필수·8MB·4:5~1.91:1·10장·50건/24h). **사용자 확정: 이미지 추론(비전) 미사용 — 사진 설명 텍스트 직접 입력**(환각이 운영자 명의 공개 게시물에 반영되는 위험 제거·비용 0). 구현: `post_drafts` 표(image_token 유니크 32hex·status 6종·caption_history·failure_kind)·`PostDraft`(상태 전이·mark_draft!·fail!(temporary→approved 복귀)·fail_stale_publishing!(10분))·`PostDrafts::ImageStore`(JPEG 매직바이트 FF D8·8MB·10장)·`UploadsController`(**SEC-001 유일 공개 예외** — /uploads/<토큰>/<n>·경로 순회 방어)·Instagram::Client 발행 4종+PublishPermission/PublishRateLimitError(오류 계층은 RateLimitError 정의 뒤 배치 — 자동 로딩 함정)·`PostDrafts::{GenerateCaptionService(캡션 예시 10개+사진 설명·high·2200자 가드), PublishService(PUB-001~006·캐러셀 3단계·오류 3분류 — permission/rate_limit failed 고정·temporary approved 복귀·[다시 발행])}`·잡 2종(비동기 — 504 실측 준용)·게시글 작성 화면(사진 **한 장씩 순차 업로드 Stimulus** — 모바일 대용량 단일 요청 타임아웃 회피·장별 상태·CSRF 직접 첨부)+application_helper 상태 라벨/톤. **리뷰 1차 CHANGES_REQUESTED — BLOCKER: 발행 체인에 caption 미전달(본문 없는 캐러셀 공개 직전·전수 grep으로 발견)·CRITICAL: 발행 TOCTOU(더블클릭 시 2회 공개 발행 — update_all CAS로 점유·SendRepliesJob 패턴)·MAJOR: 잡 사망 시 publishing 영구 고정(fail_stale_publishing! 10분)·W4** → 수정 → 재검토 APPROVED(update_all 뒤 @draft.reload dirty 원복 함정 포함). **브라우저 실행 검증(3100)에서 단위 테스트 미탐지 CRITICAL 발견: edit 뷰의 button_to가 수정 폼(form_with) 안에 중첩 → 브라우저가 안쪽 폼 폐기 → [초안 생성]·[승인·업로드] 완전 무동작** → 폼 분리 해소+publishing 잔존 "다시 발행" 라벨 정정. 검증 스크립트 함정: runner WebMock은 `enable!`+`extend WebMock::API`·**스텁 content는 이중 인코딩 문자열**({caption}.to_json — 객체면 chat_json이 Hash를 주고 parse_caption JSON.parse(Hash#to_s) 실패로 "응답 비어 있음" 오진)·finish_reason "stop"+usage 필수·테스트 실행이 post_drafts·operators 표를 비움(브라우저 검증 전 시드 재실행)·서버 재시작 시 세션 소실·IAB 파일 선택 미지원(페이지 컨트롤러 data URL로 fetch 검증). PRD F10·9.7·8.6·10.1.1 콘텐츠 발행·11.5·12.1·15.2·19.8(PUB-001~006). 게이트: **843 runs 3,556 assertions 0 failures·RuboCop 0·Brakeman 0·bundler-audit 0·importmap 0**. 이관: 첫 실제 발행 시 publish 권한 실측(미부여 시 화면 안내)·개발 DB db:migrate·비율 서버 미검증(인스타 오류 안내)·사진 재업로드/순서 변경 미지원·uploads 백업 커버리지 | PRD.md, db/migrate/, app/(models·services·jobs·controllers·views·javascript·helpers), config/(routes·environments), test/, `_workspace/` | 절약 모드 병렬 배치 Full(사용자 요청 — 게시글 생성) |
| 2026-12-29 | **게시글 작성 UX 개선 — 첫 실사용 피드백 3건 + 플로우 한 화면 통합(Fast)**: 첫 실사용(아이폰·사진 3장·실제 Z.ai 캡션 생성 성공) 후 피드백 — ① 사진 3장 업로드 완료인데 "0/10장"(캡션 생성 뒤에야 갱신) → 카운터를 Stimulus target으로 만들어 업로드 성공 시마다 실시간 갱신(브라우저 실측 0/10장→1/10장) ② 캡션 textarea 고정 높이(긴 글 잘림) → 신규 auto_grow_controller(connect+input마다 scrollHeight 확장·상한 600px·설명·메모에도 적용) ③ 캡션 없을 때 빈 편집칸+[수정 저장] 활성 → 혼란 → caption.blank?면 textarea 대신 안내 문구·[수정 저장]은 캡션 없을 때 "설명 저장" 라벨·update에서 빈 초안의 caption 파라미터 무시. **플로우 한 화면 통합(사용자 지시 "프로세스가 나눠져 있다")**: new.html.erb 단일 화면(사진 선택+설명·메모+[초안 만들고 생성] 한 버튼) → 신규 post_draft_create_controller가 submit 가로채 create(JSON 분기: {id·add_image_url·generate_caption_url·edit_url})→사진 한 장씩 순차 업로드→generate_caption→edit 이동(비-JS HTML 폴백 유지·[승인·업로드]는 PUB-001대로 edit에서 별도). 브라우저 전 경로 실측(change 이벤트 파일 수집→버튼 한 번→create→3장 업로드(서버 images=3)→generate→edit "초안 생성 중"→스텁 잡→캡션 반영). 검증 함정 신규 기록: 이 앱의 Stimulus 액션은 이벤트명 생략형이라 **input 요소 기본 이벤트는 input(change 합성은 무동작 — 실사용은 브라우저가 input+change 동시 발사)**·페이지 로드 직후 dispatch는 Stimulus 미연결(2초 대 후 재시도)·**SW/캐시가 이전 응답을 보여줄 수 있음(캐시 버스팅 쿼리로 진단)**·runner WebMock은 enable!+extend WebMock::API+스텁 content 이중 인코딩 문자열+finish_reason "stop" 필수. 844→846 runs 0 failures | PRD.md(9.7 갱신 없음 — 화면 구성 동일), app/(controllers·views·javascript), test/, `_workspace/` | 절약 모드 Fast(첫 실사용 피드백) |

## 구현 진행 상황 (로드맵)

PRD.md 15장(v1.0 MVP) 기준. 1·2단계는 Batch A·R·V·B, 3단계는 Batch C, 4단계는 Batch D로 구현했다(3·4단계는 커밋 대기 — 요청 시 main에 직접 반영).

| 단계 | 범위 | 완료 기준(PRD) | 상태 |
|:---|:---|:---|:---|
| 1 | 최초 설정·로그인(F1), 인스타그램 연결(F2) | 실제 계정으로 연결 검사 3단계 통과, 연결 정기 확인 동작 확인 | 🟨 구현 완료(Batch A·R·V) — 2026-12-11 실제 계정으로 연결 검사 3단계 통과·'지금 확인' 동작 확인(PRD 14장). 운영 배포 뒤 주기 연결 확인(하루 2회) 남음 |
| 2 | 말투 학습(F3), 댓글 수집(F4) | 과거 대댓글로 말투 프로필 생성, 새 댓글 1분 내외 수집 | 🟨 구현 완료(Batch B, 2026-12-11) — 가짜 응답으로 프로필 생성·수집 흐름 검증(테스트 378개·실행 검증). 실제 계정으로 프로필 생성과 수집은 운영자 확인 몫(14장 #8~#11), main 병합 완료 |
| 3 | 답글 생성(F5), 발송(F6) | 가짜 응답으로 전체 흐름 검증, 실제 계정으로 1건 발송 | ✅ 구현 완료(Batch C, 2026-12-12) — 가짜 응답 체인 검증(테스트 515개·리뷰 APPROVED·실행 검증 9확인) + **실제 1건 발송·삭제 실측 완료**(JSON 본문 수용 확인·#100 필드 발견 — 10.1.1). 남음: 숨긴 댓글 등록 오류 코드(#6), 커밋 대기 |
| 4 | 대시보드(F7), 댓글함(F8), 설정(F9) | 승인 모드로 며칠 운영하며 말투 확인 | ✅ 구현 완료(Batch D, 2026-12-12) — 화면 3종·행 작업·봇 켜기 검증(테스트 613개·리뷰 APPROVED·실행 검증 22확인) + Batch E 전 화면 UI 리퍼블리싱·결함 2건 수정(테스트 623개·브라우저 실측). 승인 모드 며칠 운영 확인은 운영 배포 뒤, 커밋 대기 |
| 5 | 운영 전환 | 16장 체크리스트 통과 후 자동 모드 전환 | ⬜ 미착수 |

**1단계 구현 요약(Batch A + Batch R + Batch V, 2026-12-10~11) — 검증: 테스트 194개(917단언)·게이트 통과·리뷰 BLOCKER 0. 기록 `_workspace_prev3/`(V)·`_workspace_prev2/`(R)·`_workspace_prev/`(A)**

- 인증: `Operator`, `Authentication` concern(기본 로그인 요구), `SessionsController`, `SetupsController`. 관리자가 없으면 로그인이 필요한 화면과 로그인 화면은 최초 설정 화면으로 보낸다
- 연결: `InstagramConnection`, `InstagramConnectionCheck`, `InstagramConnections::{Verify,Connect,CheckConnection,Disconnect}Service`, `VerifyConnectionJob`, `CheckInstagramConnectionJob`, `InstagramConnectionsController`와 연결 화면(절차 안내·토큰 등록·검사 결과·계정 정보). 운영 주기 작업은 연결 확인(하루 2회, 03·15시)과 끊긴 검사 마감(매시)
- 클라이언트: `Instagram::Client`(`graph.facebook.com` — 게시글 필드 `caption`·`media_product_type`, 목록 조회 `since:`·`until_ts:`), `ZAi::Client`. 오류 계층은 `app/services/instagram.rb`·`z_ai.rb`
- `BotSetting`은 데이터 계약·범위 검증·`stop!`만 둔다. 라우트는 `resource :setup` · `resource :session` · `resource :instagram_connection`(+ `check`), root는 임시로 연결 화면(대시보드는 4단계가 가져간다). 연결 상태는 `active` / `check_failed` / `error` 3종이고 토큰 만료·갱신 시각은 저장하지 않는다(PRD 8.2, 11.1)

**2·3단계 구현 요약(Batch B·C) — 검증: 2단계 378개·3단계 515개(2,266단언)·게이트 통과·리뷰 APPROVED(3단계 루프 2회)·실행 검증(2단계 33확인·3단계 스모크 9확인). 기록 `_workspace/`**

- 2단계 저장: `instagram_posts`·`instagram_comments`·`collection_states`·`tone_examples`와 `bot_settings` 학습 열(마이그레이션 5개 — 추가 전용, PRD 11.2)
- 2단계 수집: `CollectCommentsJob` → `CommentCollections::{RunCycle,SyncPosts,ScanPost}Service`. 매분 틱에 시작 가드(연결 없음·연결 오류·멈춤·주기 전·잠금) → 게시글 목록 동기화 → 댓글 수 비교로 변경 조회·새로고침 조회를 최신순으로(주기당 합계 50페이지) → 상태 기록. 재시도하지 않는다(멈춤·백오프가 상한). `SyncRecentPostsService`는 학습이 쓰는 공개 진입점(게시글 단위 수집 잠금)
- 2단계 학습: `LearnToneJob` → `ToneLearnings::{BuildExamples,GenerateProfile}Service`. 최근 게시글 30개에서 방문자 최상위 댓글·계정주인 대댓글 쌍을 만들고 Z.ai로 7항목 프로필을 생성한다(LRN-001~009, SEC-005). 연결 검사 통과 뒤·주 1회·'다시 학습' 버튼에서 실행
- 3단계 저장·생성: `instagram_replies`(GEN-011 활성 1행 부분 유니크)·comments 건너뜁 기록 열(11.3), `ReplyGenerations::{PendingTargetsQuery,GenerateReply,RegenerateReply}` → `GenerateRepliesJob`(수집 완료 뒤·봇 켜짐 때만). 건너뜁 사유 10종 라벨(GEN-001~003), 가드 5종→1회 재생성→보류(GEN-006~009), Z.ai 1회 재시도(GEN-010·012), `reasoning_effort` low(10.2)
- 3단계 발송: `SendRepliesJob`(간격 10~40초 RPL-005 · 발송 직전마다 시간당 상한 재계산 RPL-006 · 재시도 전 게시 확인 RPL-008 · 5분×2 RPL-009) → `ReplyDeliveries::DeliverReplyService`(직전 확인+연결 가드 RPL-004·ACC-005 · 계정 제한 `BotSetting.stop!` 전용 결선 RPL-010 · 성공 후 `author_kind=bot` 저장 LRN-002)·운영자 작업 6종(RPL-011~013 — UI는 4단계 F8이 호출)

- 공용품 먼저: 한 기능이 다른 기능의 내부 로직을 재사용하면(2단계 — 말투 학습이 댓글 조회 코어를 씀) 그 공용품을 기반 파형(직렬)으로 먼저 만든 뒤 병렬한다. Batch B(2단계): 기반 F1(스키마·모델·Query) → F2(조회 코어) → 3-P(수집 주기 ∥ 말투 학습 ∥ 화면) → 3-S(결선·공유 테스트 인프라) → 7-P(테스트 3분할). 힌트용이며 실행 판정은 언제나 Phase 1-P의 3조건이 우선한다
- 화면 3종은 병렬 후보: 4단계 F7(대시보드) ∥ F8(댓글함) ∥ F9(설정) — 기존 도메인을 읽는 화면이라 컨트롤러·뷰 소유권 분리가 쉽다
- 순차 의존·계약 변경은 직렬: 3단계는 F6이 F5 산출물을 발송한다. 기존 테스트가 깨지는 계약 변경은 테스트 재작성을 리뷰 앞에 둔다(`3 → 7 → 4 → 5 → 6 → 7` — Batch R·V·B). 1단계는 파형 2개 + 통합 2회로 나눴다(기반 → 통합 → 연결 도메인 ∥ 봇 설정 모델 → 연결 화면 → 통합)
- 테스트 작성(7-P)은 파일 소유권별 분할(클라이언트 ∥ 도메인 모델·서비스·잡 ∥ 컨트롤러·통합)이 효율적이었다. 실행은 직렬화 래퍼로 한 번에 하나만
- 공유 파일(병렬 태스크에서 직접 수정 금지 → 기반 또는 통합 3-S에서 단 1회 처리): 마이그레이션 체인·`db/schema.rb`, `config/routes.rb`, `config/recurring.yml`, `config/locales/ko.yml`, 공통 레이아웃·파셜, `Gemfile`/`Gemfile.lock`, `test/test_helper.rb`·공유 fixture·공유 스텁

**구현 시 확정할 사항** (확정되면 이 파일과 PRD에 반영):
- **운영자 실계정으로 남은 확인**(개발 DB 토큰으로 하네스가 호출하지 않는다): 14장 #3(계정 유형 오류 문구 — 개인 계정 필요)·#7(개발 모드 장기 운영 — 시간 관찰, 12-12 기준 2일차 정상). 완료: #6 숨긴 댓글 등록은 **오류 없이 허용**(RPL-004 직전 확인이 유일 방어선)·#8~#11·실제 1건 발송·삭제·JSON 본문 수용·#100 필드 발견(2026-12-12 — PRD 10.1.1·14장·16장). 확인 절차: 연결 화면 '지금 확인' → '다시 학습'(credentials `z_ai.api_key` 등록 필요) → `bin/rails runner "CollectCommentsJob.perform_later"`.
- **봇 켜기 3조건(RPL-014·LRN-005)**: 확정 완료(PRD F9 — 연결 `active` · AI 키 등록 · 학습 예시 1쌍 이상 또는 말투 가이드). 검증 서비스·설정 화면·말투 가이드 입력 창은 Batch D에서 구현했다. 3단계 계약(POST 본문·직전 가드·계정 제한 전용 결선·GEN-011 인덱스·이력 설계·잡 체인)도 구현 완료 — PRD v0.8·`_workspace_prev5/`(Batch C 기록) 참조.

작업 재개 가이드: `.zcode/progress.json`의 `currentPhase`를 확인한다. `awaiting_approval`이면 플랜(`_workspace/01_plan.md`)을 재요약한 뒤 승인을 기다리고, 그 외에는 해당 Phase부터 재개한다. 세부는 `HARNESS_CONVENTION.md` §8.2.
