# 01_plan.md — Instagram 연결 방식을 Unified Login으로 전환 (Batch R)

- 일자: 2026-12-10 · 모드: 절약(`/insta_management_bot_orchestrator_lite`) · 규모: **Full**(단일 작업·순차 의존 → 병렬 배치 아님)
- 브랜치: `batch-a-foundation`(main 미병합, 작업 트리 깨끗함). 이전 기록은 `_workspace_prev/`.

## 배경

- Meta 공식 가이드 "Migrate to the Instagram API with Unified Login"(2026-11-11 갱신): **"Newly created apps can't set up the Instagram API with Instagram Login."** 기존 연동은 당장 계속 동작(종료일 미정).
- 새 앱은 Instagram API with Unified Login만 쓸 수 있다: 호스트 `graph.facebook.com`, 권한 `instagram_basic`·`instagram_manage_comments`, 토큰은 Business Integration System User Access Token(갱신 API 없음, 만료 여부는 앱 설정에 따르고 기본은 만료 없음).
- PRD 10.1.1과 Batch A의 `Instagram::Client`·연결 검사·토큰 갱신은 Instagram 로그인 방식 전제라 새 앱의 토큰으로는 동작하지 않는다.

## 범위

**포함**
- PRD v0.3: F2 전제·명세, 6장 우선순위 표(연결 행), 8.2, 9.2·9.5, 10.1·10.1.1, 11장 개념·11.1, 14장(리스크 #4·미검증), 15.1·15.3, 16장, 17장 #11, 19.2 ACC-003·ACC-004
- `Instagram::Client`·오류 계층, 연결 검사·연결(교체)·연결 확인 서비스, 잡 2종, 모델·마이그레이션, 컨트롤러·라우트·주기 설정, 연결 화면 5종·헬퍼
- 영향받는 테스트 전부 재작성(클라이언트·에러·서비스·잡·모델·컨트롤러·통합·공유 지원 파일)
- `AGENTS.md`, 오케스트레이터 스킬의 PRD 절 색인

**제외(후속)**
- 인앱 로그인(Facebook Login for Business OAuth: 앱 비밀키·HTTPS 리디렉션 필요) — PRD 15.3(v1.2) 유지
- 만료 있는 토큰의 갱신(토큰 관리 API: `business_management`·`appsecret_proof` 필요) — 실연결 검증에서 만료 설정을 확인한 뒤 판단
- 웹훅(F4·v1.1), 대댓글 등록 본문 전송 방식(3단계 F6)

## 설계 결정 (PRD에 그대로 반영)

| # | 결정 | 근거 |
|:---|:---|:---|
| D1 | 토큰은 **앱 대시보드에서 발급해 붙여넣는 방식 유지** | 개발 모드에서 앱 역할이 있는 본인 계정은 표준 접근만으로 테스트 가능(심사 불필요). 토큰은 한 번만 표시됨 |
| D2 | 검사는 3단계 유지: ① 계정 정보(`GET /me/assigned_instagram_accounts` → 첫 계정 `GET /{계정ID}`) ② 게시글 목록 ③ 댓글 조회. ①은 호출 2회 | `/me`는 인스타 계정이 아니라 시스템 사용자를 가리킴. 단계 표시·`step_account` 열은 그대로 |
| D3 | 계정 유형 판정은 **오류 메시지 기반**: 코드 10 + "account type is not business or creator" → `Instagram::AccountTypeError`(권한 부족의 하위) | Unified Login의 IG User에 `account_type` 필드가 없음. 검사 통과 자체가 전문가 계정임을 보증 |
| D4 | **토큰 자동 갱신·만료 임박 상태 제거**, '하루 2회 연결 확인'으로 대체 | 갱신 API 없음·만료 시각을 알 수 없음. 토큰은 앱 제거·포트폴리오 이동으로 무효화될 수 있어 정기 확인 필요 |
| D5 | 연결 상태 `active / check_failed / error`(＋연결 없음). '오류'만 봇 정지 | 8.2 단순화. '확인 실패'는 일시 오류·한도 |
| D6 | 저장 구조: `token_refreshed_at`·`token_expires_at` 제거, `last_refresh_*` → `last_check_*` 이름 변경 | 갱신 개념 소멸. 이름이 뜻과 같게 |
| D7 | 클라이언트 `media_list`의 `since`·`until` 제거, 계정 필드에서 `user_id`·`account_type` 제거 | Unified Login 문서에서 확인되지 않은 매개변수·필드는 싣지 않음(2단계 F4에서 문서 확인 뒤 추가) |
| D8 | `POST /{댓글ID}/replies` 등 나머지 엔드포인트는 호스트만 변경 | 공식 Comment Moderation 가이드: 경로·본문 동일 |

## 대상 파일

| 구역 | 파일 | 변경 |
|:---|:---|:---|
| 클라이언트 | `app/services/instagram/client.rb` | `BASE_URL` 교체, `assigned_accounts` 추가, `account_info(account_id:)`, `refresh_token` 제거, 필드 정리 |
| 오류 계층 | `app/services/instagram.rb` | `AccountTypeError` 추가(코드 10 + 계정 유형 메시지) |
| 검사·연결 | `app/services/instagram_connections/verify_service.rb`·`connect_service.rb` | D2·D3, 연결 속성 정리 |
| 연결 확인 | `refresh_token_service.rb` → `check_connection_service.rb` | 갱신 → 계정 조회 확인(D4) |
| 잡 | `refresh_instagram_token_job.rb` → `check_instagram_connection_job.rb` | 클래스·파일 이름 변경 |
| 모델 | `app/models/instagram_connection.rb` | 상태 3종·`record_check!`, 만료·갱신 메서드 제거 |
| | `app/models/instagram_connection_check.rb` | `ERROR_GUIDES` 문구(권한 이름·계정 없음) |
| DB | `db/migrate/*_rework_instagram_connection_token_lifecycle.rb`, `db/schema.rb` | D6, 상태값 마이그레이션 |
| 웹 | `config/routes.rb`, `instagram_connections_controller.rb`, `config/recurring.yml`, `app/helpers/instagram_connections_helper.rb` | `check` 액션·라우트·주기 작업 이름, 문구 |
| 화면 | `app/views/instagram_connections/{_setup_guide,_token_form,_status_notice,_account_info,_check_result}.html.erb` | 절차 5단계·문구·행 변경 |
| 테스트 | `test/services/instagram/*`, `test/services/instagram_connections/*`, `test/jobs/*`, `test/models/instagram_connection*_test.rb`, `test/controllers/instagram_connections_controller_test.rb`, `test/support/*` | 새 계약으로 재작성 |
| 문서 | `PRD.md`, `AGENTS.md`, `.zcode/skills/insta-management-bot-orchestrator/SKILL.md` | 10.1.1 재작성, 규칙·진행 상황·색인 |

## 관련 Rule ID (PRD 19장)

- **변경**: ACC-003(자동 갱신 → 하루 2회 연결 확인), ACC-004(만료 임박·갱신 실패 경고 → 연결 확인 실패 경고)
- **유지·적용**: ACC-001·002·005·006·007, SEC-004, COL-004(한도 분류), RPL-010(계정 제한), PRD 10.1.1 오류 분류

## PRD / AGENTS.md 수정 항목 (Phase 2)

- PRD: 문서 버전 v0.3, L139 연결 행, F2(L194–233), F4 캡션 메모(L267), 8.2(L455–459), 9.2(L528·530), 9.5(L550–559), 10.1·10.1.1(L567–640), 11장(L698)·11.1(L726–740), 14장(L873·L882–889), 15.1(L899)·15.3(L916), 16장(L925–929), 17장 #11(L971), 19.2(L1025–1026)
- AGENTS.md: L12 외부 연동, L21 구성도, L95 ACC 요약, L110 잡 이름, 변경 이력, 구현 진행 상황 표·요약(L179)·확정할 사항(L192–195)

## 모호점·미검증 (실연결에서 확정 — PRD 14장에 기록)

1. 앱 소유 비즈니스 포트폴리오와 인스타 계정의 포트폴리오가 같아도 토큰 발급·호출이 되는지
2. 대시보드 발급 토큰의 만료 설정(기본 만료 없음인지) — 설정 미리보기로 확인
3. 코드 10 계정 유형 메시지가 실제로 그 문구로 오는지(D3)
4. `GET /{계정ID}`의 `name`·`followers_count`·`media_count`와 댓글 `username`·`from` 조회 여부
5. 캡션 조회 가능 여부(14장 #4·17장 #11 — Unified Login 기준으로 재확인)
6. 대시보드 메뉴 명칭·절차(F2 안내의 정확성), 개발 모드로 장기 운영 가능한지

## 위임 계획 (프로필: 절약 lite 3종, 실측은 기존 기록으로 생략)

| 단계 | 에이전트 | 범위 | 산출물 |
|:---|:---|:---|:---|
| 3-D1 | developer-lite | 클라이언트·오류 계층(+ 사용량 헤더 유지) | `_workspace/03_implementation.md` |
| 3-D2 | developer-lite | 모델·마이그레이션·서비스 4종·잡·컨트롤러·라우트·주기 설정·화면·헬퍼 | 〃 |
| 7-T1 | tester-lite | 공유 지원 파일·클라이언트·에러·서비스·잡 테스트 재작성 | `_workspace/07_test_report.md` |
| 7-T2 | tester-lite | 모델·컨트롤러·통합 테스트 재작성, Rule ID별 시나리오 점검 | 〃 |
| 5 | reviewer-lite | 읽기 전용 리뷰(1-hop) | `_workspace/05_review.md` |
| 6 | developer-lite | 리뷰 지적 최소 수정 | 〃 |

- **순서 조정**: 기존 테스트가 계약 변경으로 깨지므로 테스트 재작성(7-T1·T2)을 리뷰 전에 1회 선행한다 → `3 → 7(재작성) → 4 게이트 → 5 → 6 → 7(전체 실행) → 8 → 9`.
- 테스트 실행은 한 번에 하나만(`tmp/rt.sh`). 외부 API 실호출 금지(PRD 12.6) — `bin/rails runner`·콘솔은 WebMock이 꺼져 있으므로 검증에 쓰지 않는다.

## 리스크와 검증

- 새 계약은 문서 기준 — 대시보드 실제 화면·응답은 운영자의 실연결 검증으로 확정(위 미검증 6건).
- 검증: `bin/rubocop`·`bin/rails zeitwerk:check`·`bin/rails test`(전부 통과), `bin/ci`, 테스트 환경 서버로 연결 화면 5종 기동 확인(외부 호출 없음).
- UI Bowl 조회는 생략 — 기존 화면의 문구·행 변경이며 구성은 그대로(참조: `_workspace_prev/ui/ui_reference.md`).
