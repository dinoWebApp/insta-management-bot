# 01_plan.md — 병렬 배치 계획: Batch A (기반·1단계)

- 수정일: 2026-12-10 (수정 1회: AI 제공사 OpenAI → Z.ai, 사용자 수정 요청 반영)
- 모드: 병렬 절약(`/insta_management_bot_orchestrator_parallel_lite`) · `pipelineType`: `parallel` · 동시성 상한: 3
- 요청: "남은 구현 진행 상황들을 배치 검토해주세요." + "open ai 대신 zai 를 쓰고싶습니다."

## 0. Phase 0 컨텍스트 요약

- `progress.json` 리셋 상태·`_workspace/` 없음 → 신규 작업
- 코드베이스: Rails 8.1 스켈레톤 — 도메인 모델·마이그레이션·라우트·테스트 0개 (F1~F9 전부 미구현)
- 기준선 게이트: `bin/rubocop` 0건 · `bin/rails zeitwerk:check` OK · `bin/rails test` 0 runs · `bin/bundler-audit` 취약점 0건
- Git: `main` 1커밋. 미커밋 = 젬 보안 수정 3파일(`Gemfile`·`Gemfile.lock`·`config/application.rb`) + 문서(`ARCHITECTURE_CONVENTION.md`·`AGENTS.md`·`HARNESS_CONVENTION.md`) + `.zcode/` — 오늘 하네스 구성·젬 수정 산출물이며 기준선 게이트 통과의 전제
- 확인된 공백: `config.time_zone` 미설정 · credentials에 `active_record_encryption` 키 없음(키 이름만 확인, 값 미열람) · `bcrypt` 주석 처리·`webmock` 미포함 · 공통 레이아웃 기본값 · locales `en.yml`만 · Z.ai API 키 등록 경로 없음

## 1. 남은 구현 범위와 배치 로드맵 (검토 결과)

| 배치 | 범위(로드맵 단계) | 병렬 판정 | 비고 |
|:---|:---|:---|:---|
| A | 1단계 기반 — F1 인증 · F2 연결 · Instagram/Z.ai 클라이언트 · 봇 설정 모델 | 2회에 나눠 병렬 + 통합 2회 | **이번 실행 권장** |
| B | 2단계 — F3 말투 학습 ∥ F4 댓글 수집 | 병렬 2 + 통합 | A 산출물(클라이언트·연결·설정 모델) 위에서만 성립 |
| C | 3단계 — F5 답글 생성 → F6 발송·개입 | 병렬 아님 | 순차 의존(F6은 F5 산출물 발송) + `Reply` 공유 모델 → 일반/절약 파이프라인 권장 |
| D | 4단계 — F7 대시보드 ∥ F8 댓글함 ∥ F9 설정 화면 | 병렬 3 + 통합 | 기존 도메인을 읽는 화면 3종 |
| E | 5단계 — 운영 전환 | 코드 배치 아님 | 16장 체크리스트(실계정 검증은 운영자) · 운영 절차 문서 · 배포(git-deploy) · 승인 모드 운영 |

- AGENTS.md 힌트(F3∥F4, F7∥F8∥F9, 3단계 후보 아님)는 판정과 일치 — 완료 보고 전에 "1단계 wave 분해·클라이언트/설정 모델 선행"을 힌트에 추가
- 한 번에 전 구간을 넣을 수 없는 이유: F1→F2→(F3∥F4)→F5→F6 순차 의존 + 마이그레이션·라우트·레이아웃이 공유 파일

## 2. Batch A 태스크 분해·파일 소유권 표

| ID | 태스크 | 분류 | Rule ID | 소유 파일(화이트리스트) |
|:---|:---|:---|:---|:---|
| A1 | 인증(F1) | 병렬 wave 1 | SEC-001·002·003 | `app/models/operator.rb` · `app/controllers/concerns/authentication.rb` · `app/controllers/sessions_controller.rb` · `app/controllers/setup_controller.rb` · `app/views/sessions/new.html.erb` · `app/views/setup/new.html.erb` |
| A2 | Instagram 클라이언트(10.1) | 병렬 wave 1 | SEC-004·006, 10.3 재시도 상한 | `app/services/instagram/**` (`client.rb`·`error.rb`) |
| A4 | Z.ai 클라이언트(10.2) | 병렬 wave 1 | SEC-004·005·006, 10.3 재시도 상한 | `app/services/z_ai/**` (`client.rb`·`error.rb`) — 상수 `ZAi::Client` |
| S1 | 통합 1차 — 스키마·인프라·결선 | 통합(직렬) | SEC-001(결선)·002(DB 보장)·004(암호화 키), DSH-001(시간대) | `Gemfile`·`Gemfile.lock` · `config/application.rb` · `config/credentials.yml.enc` · `config/environments/test.rb` · `config/initializers/filter_parameter_logging.rb` · `db/migrate/*`(3개, 단 1회)·`db/schema.rb` · `app/controllers/application_controller.rb` · `config/routes.rb` · `app/views/layouts/application.html.erb` · `app/views/shared/_flash.html.erb` · `config/locales/*` · `test/test_helper.rb` · `test/fixtures/{operators,instagram_connections,bot_settings}.yml` · `test/support/**` |
| A3 | 인스타그램 연결(F2) | 병렬 wave 2 | ACC-001~006, SEC-004 | `app/models/instagram_connection.rb` · `app/services/instagram_connections/**` · `app/jobs/verify_connection_job.rb` · `app/jobs/refresh_instagram_token_job.rb` · `app/controllers/instagram_connections_controller.rb` · `app/views/instagram_connections/**` · `app/helpers/instagram_connections_helper.rb` |
| A5 | 봇 설정 모델(F9 데이터 계약) | 병렬 wave 2 | F9 범위 검증, LRN-005·RPL-014(데이터 기초) | `app/models/bot_setting.rb` |
| S2 | 통합 2차 — 결선 | 통합(직렬) | ACC-003(주기 결선), SEC-001(라우트 보호) | `config/routes.rb` · `config/recurring.yml` · `app/views/layouts/application.html.erb` · fixture 보정 |

### 병렬 안전 판정(3조건)

- wave 1 (A1 ∥ A2 ∥ A4): 소유권 분리 ✓ · 상호 의존 없음 ✓(클라이언트 2종은 순수 라이브러리) · 공유 파일 미수정 ✓
- wave 2 (A3 ∥ A5): 소유권 분리 ✓ · A3은 완료된 선행 산출물(A1 concern·A2 클라이언트·S1 스키마)만 참조 ✓ · 공유 파일 미수정 ✓
- 탈락(통합으로 이월): 마이그레이션 전부 · `config/routes.rb` · 공통 레이아웃·파셜 · `ApplicationController` 인증 결선 · `Gemfile` · 시간대·암호화 키 · 공유 테스트 인프라

### 실행 순서 (파이프라인)

`0 → 1-P → ✋승인 → 2(문서 현행화 + 하네스 산출물 동기화) → 3-P wave1(A1∥A2∥A4) → 3-S-1 → 3-P wave2(A3∥A5) → 3-S-2 → 4 → 5 → 6? → 7-P → 7-S → 8 → 9`

- 표준 순서(`3-P → 3-S`)와 달리 wave 사이에 통합 S1을 한 번 더 둔다 — 마이그레이션을 wave 2 전에 만들어 F2 모델(암호화·상태 전이)을 실제 테이블로 검증하기 위함(분해 재조정)
- 호출 프로필: Developer·Reviewer·Tester 모두 `-lite`
- 7-P 테스터 4개: T-A1(SEC-001~003) · T-clients(A2·A4, 가짜 응답) · T-A3(ACC-001~006) · T-A5(설정 범위)

## 3. Z.ai 전환에 따른 수정 사항 (수정 요청 반영)

### 3.1 공식 문서로 확인한 사양 (2026-12-10 확인)

- 엔드포인트: `POST https://api.z.ai/api/paas/v4/chat/completions`, `Authorization: Bearer <키>`
- 구조화 출력: `response_format: {"type": "json_object"}` (JSON 모드). 적용 모델 GLM-5.4·GLM-5.3-Flash·GLM-5.3. 구조는 시스템 메시지에 명시하고 애플리케이션에서 검증 — 스키마 강제 아님
- 종료 사유 `finish_reason`: `stop` · `tool_calls` · `length` · `sensitive` · `model_context_window_exceeded` · `network_error` / 사용량: `prompt_tokens`·`completion_tokens`·`total_tokens`
- 모델별 가격(USD/100만 토큰, 입력/캐시/출력): `glm-5.3-flash` 0.15/0.03/0.50 · `glm-5.3-flashx` 0.37/0.075/1.25 · `glm-5.3`·`glm-5.4` 1.4/0.26/4.4
- `glm-5.3-flash`는 사고(thinking)를 끌 수 없음 → 사고 토큰이 출력에 포함
- 주요 오류: 1000·1001·1003 인증 / 1113 잔액 부족 / 1210~1215·1261 잘못된 요청 / 1211 모델 없음 / 1301 민감 내용 / 1302·1305·1308 한도·과부하 / 500·1200·1230·1234 일시 오류
- 코딩 플랜: "지원되는 도구·제품에서만 사용 가능, 플랜 밖 API 호출은 불가" → 봇 운영에는 Z.ai **일반 API 키**(사용량 과금)가 필요

### 3.2 문서 변경점 (Phase 2)

- PRD 2.3(L60)·10장 머리말(L540)·SEC-006(L871): OpenAI → Z.ai
- PRD 10.2(L581–595): API·기본 모델·출력 형식(JSON 모드 + 앱 검증)·응답 처리(`content`만 답변으로 사용, `finish_reason` 분기: `sensitive`=거부, `length`=불완전 → 실패)·오류 분류(재시도 1회 대상 / 즉시 실패)·비용·키 관리(일반 API 키)·출처 URL 교체
- PRD F9(L409)·17장 #9(L824): 기본 모델 `gpt-6-luna` → `glm-5.3-flash`. AI 모델 설정은 JSON 모드를 지원하는 3종 중 선택으로 제한 권장
- PRD 7장 F1·F2·F9, 8.2, 11장, 15.1, 10.1·10.3: Batch A 계획 원문대로 (API 버전·엔드포인트·오류 분류 확정, 테이블 3개 계약, 설정 모델 선행)
- AGENTS.md L12·L24·L38·L104·L117 + 기술 스택(미선택 3종 확정)·시간대·구현 진행 상황·병렬 배치 힌트·변경 이력
- 하네스 산출물 동기화(`$harness` 스킬 절차): 프로필 6개(OpenAI 언급 14줄) · orchestrator 스킬 3줄 · git-deploy 스킬 2줄 · `HARNESS_CONVENTION.md` L27

## 4. 구현 수준 결정 사항 (권고안 — 승인으로 확정, 수정 요청으로 변경 가능)

| # | 항목 | 권고 |
|:---|:---|:---|
| D1 | 운영자 인증 | `has_secure_password` + `bcrypt`, 세션 쿠키, 컨트롤러 concern. 추가 인증 젬 없음 |
| D2 | 인증 결선 | `ApplicationController`에서 기본 보호(deny-by-default), 최초 설정·로그인만 제외 → 새 컨트롤러는 기본적으로 로그인 필요(SEC-001) |
| D3 | 로그인 시도 제한 | Rails 내장 `rate_limit`(3분 10회, 캐시 기반) |
| D4 | 외부 API 클라이언트 | 표준 라이브러리 `Net::HTTP` 기반 Service 객체(`Instagram::Client`·`ZAi::Client`) + 오류 계층. HTTP 클라이언트 젬 추가 없음 |
| D5 | 테스트 HTTP 스텁 | `webmock`(test 그룹) + 전역 `disable_net_connect!` → 테스트에서 외부 API 실호출 원천 차단 |
| D6 | 시간대 | `config.time_zone = "Seoul"`, DB는 UTC 저장(Rails 기본) → 원본 시각 보존 + 화면 한국 시간 |
| D7 | 토큰 암호화 키 | Active Record `encrypts`. credentials에 키 발급·등록(키 값 미출력·미기록), test 환경은 고정 테스트 키 |
| D8 | 검사에 실패한 새 토큰 | 기존 연결을 보존하고 검사 결과만 표시(정상 연결을 실패 토큰으로 덮어쓰지 않음) — Phase 2에서 확정 |
| D9 | AI 제공사·기본 모델 | Z.ai(`api.z.ai`) · 기본 `glm-5.3-flash`, 설정에서 변경. 키는 서버 설정에 등록(일반 API 키) |
| D10 | Z.ai 호출 방식 | `response_format: json_object` + 시스템 메시지에 JSON 구조 명시 + 애플리케이션 파싱·검증. 답변은 `message.content`만 사용(`reasoning_content` 제외) |
| D11 | Z.ai 오류 분류 | 일시 오류·한도·과부하만 재시도 1회(GEN-010). 인증·잔액 부족·민감 내용·잘못된 요청은 재시도 없이 즉시 '생성 실패' |
| D12 | Z.ai 요청 파라미터 | `user_id` 미전송(SEC-005 — 방문자 아이디 미포함). `request_id`는 발급 식별자로 사용. `max_tokens` 상한으로 비용 상한 보장 |

## 5. 리스크

- 보안 중심 기반을 절약 모드(Developer 추론 수준 low)로 구현 → Reviewer(high)·테스트 게이트로 보완. 블로커 반복 시 일반 모드 전환 제안
- 통합 S1 부담이 큼 → 스키마·계약을 Phase 2 문서로 먼저 확정해 전사 수준으로 줄임
- credentials 수정(암호화 키)은 로컬 마스터 키로 암호화 — 운영은 같은 마스터 키(`RAILS_MASTER_KEY`)로 복호화
- 미커밋 변경 위에서 병렬 fan-out → 시작 전 작업 트리 백업(`tmp/`에 tar.gz, git 미추적)
- 외부 API 사양은 Phase 2에서 공식 문서로 확정 — 개발자가 추측으로 구현하지 않게 함
- **Z.ai**: `glm-5.3-flash`는 사고를 끌 수 없어 회당 비용·지연이 입력 2천 토큰 기준 대략 0.6~1.1원(사고 300~1천 토큰, 환율 가정 포함) 수준 — 운영 중 실측(17장 #9). 한국어 말투 재현 품질은 미검증 → 승인 모드로 확인
- **Z.ai**: 욕설·민감 주제 댓글은 콘텐츠 안전장치에 걸려 응답이 없을 수 있음(`finish_reason: sensitive`, 오류 1301) → 보류가 아니라 '생성 실패(사유)'로 운영자에게 넘어감. Phase 2에서 분류 확정
- 실계정 검증(연결 검사 3단계 통과·토큰 자동 갱신 확인·AI 실호출)은 운영자 몫(PRD 12.6) — 완료 보고에 '운영자 확인 필요'로 명시. 운영자 사전 준비: Z.ai 일반 API 키 발급

## 6. 검증 방법

- Phase 4: `bin/rubocop` 0 · `bin/rails zeitwerk:check` · `bin/rails test`
- Phase 5: 리뷰 1사이클(BLOCKER 0까지)
- Phase 7-P: Rule ID별 정상·경계·예외 시나리오(외부 API는 가짜 응답만) · 7-S: `bin/rails test` + `bin/rubocop` + `bin/brakeman`
- Phase 8: `bin/rails server` 백그라운드 기동 → `/up` 200 · 미로그인 접근이 로그인으로 돌려지는지 · 로그 오류 키워드 스캔 · 실호출 없음 확인
