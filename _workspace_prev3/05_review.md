# Batch V / Phase 5 코드 리뷰 (2026-12-11, Reviewer)

- 진입점: `git diff`(미커밋 12파일) + 1-hop 호출부·라우트·PRD v0.4 지정 범위 부분 읽기
- 검증: `bin/rubocop` 69 files 0 위반 · 변경 4 테스트 파일 56 runs 313 단언 0 실패 · 전체 `bin/rails test` 191 runs 898 단언 0 실패(Tester 보고와 일치, 외부 API 실호출 0 — WebMock)

## 4줄 체크리스트

- **Rule ID 정합성**: SEC-001·002(F1 L184·L192, 9.1 L524와 일치 — 관리자 없으면 보호 화면·로그인 화면 모두 최초 설정으로, `SetupsController#new`의 `Operator.exists?` 가드와 순환 리다이렉트 없음을 테스트로 고정) · SEC-003(rate_limit only: :create 3분 10회 무변경) · COL-003·10.1.1(`MEDIA_FIELDS`가 계약 표 L627과 구성·순서까지 정확히 일치, `since:`·`until_ts:` → 쿼리 `since`·`until` 유닉스 초, 의미 주석이 PRD와 동일) · DSH-004·9.5(뷰 3·4단계 문구가 PRD F2 전제 L203–204와 내용 일치, 한국어, 정적 파셜 — 뷰 쿼리 없음) · SEC-004(로그는 경로·상태만, 쿼리·토큰 제외 유지 — 기존 테스트 통과로 재확인)
- **엣지케이스·에러 처리**: `params.compact`는 nil만 제거하고 0은 유지(`since: 0` → `since=0` 전송) — 미지정 생략은 기존 테스트(since·until 없음)와 새 테스트(둘 다 전송)로 양방향 고정 · 관리자 없음 상태 이동 경로 전수 확인: `/`→setup(200) · `/login`→303 setup · `/setup/new`→200 · 보호 POST→require_login 차단 · `/logout`(skip)→303 login→303 setup 2-hop 종착, 순환 없음 · `Operator.delete_all`은 트랜잭셔널 롤백으로 복원되어 타 테스트 격리 유지(전체 스위트 독립 재현) · 병렬 첫 방문 경합은 setup create의 RecordNotUnique 마감(SEC-002, 기존 설계)
- **기존 타입·호출부 영향**: `media_list` 유일 호출부 `VerifyService`(limit: 1, 키워드 미지정 — 동작 불변; fields에 caption·media_product_type 추가는 2026-12-11 실연결 확인 필드라 안전) · `FakeInstagramClient`(`**_options`)·`connection_test_data` 영향 없음 · `new_setup_path` 라우트 존재(`resource :setup`) · `require_login`은 초기 return으로 미로그인 요청에서만 `Operator.none?` 실행(Sessions#new는 GET /login 전체에서 실행되나 단일 행 `SELECT 1 … LIMIT 1`이라 부하 무시 가능) · require_login이 before_action 체인 선두라 `set_screen` 등 후속 액션은 미로그인 시 미실행
- **판정**: APPROVED

## 지적 목록 (BLOCKER 0 · CRITICAL 0 · WARNING 2 — 코드 수정 강제 아님)

1. **WARNING** — `app/controllers/sessions_controller.rb:20-31` · F1·9.1. 관리자가 없는 상태에서 POST /session을 직접 제출하면(생성 전에 열어둔 로그인 폼·수동 요청) 로그인 폼이 422 "로그인 ID 또는 비밀번호가 올바르지 않습니다"로 다시 렌더된다. "관리자가 없으면 로그인 화면은 최초 설정 화면으로 이동"(F1 구현 방식, 9.1)과 부분 불일치. GET /login은 새 가드로 막혀 실사용 도달 경로가 사실상 없고 rate_limit(SEC-003)은 유지돼 위험도 낮음. 제안: create 첫 줄에 `return redirect_to new_setup_path, status: :see_other if Operator.none?` 추가(테스트 1개 동반).
2. **WARNING** — `test/integration/login_required_test.rb:37-53` · F1·SEC-001(테스트 보강). 관리자 없음 상태의 POST 보호 경로·DELETE /logout 이동 결과는 고정돼 있지 않다(기존 무효 접근 테스트는 관리자 있음 상태만). require_login이 모든 요청에 앞서 동작해 코드 위험은 없으나 새 가드의 POST 경로(Turbo 폼 제출 후 302→setup 도달)가 회귀 시 눈에 안 보임. 제안: 관리자 없음 테스트에 `post instagram_connection_path` → `assert_redirected_to new_setup_path` + `assert_enqueued_jobs 0`, `delete logout_path` 후 최종 setup 도달 단언 추가.

## 확인 특이사항 (지적 아님)

- `until_ts:` 인자명은 이미 승인된 편차로 AGENTS.md 코딩 컨벤션·클라이언트 주석·구현 기록에 일관 문서화 — 결함 아님(브리핑 ② 지시대로 반영 정확성만 확인).
- 기존 테스트 "media_list는 … limit과 after만 보낸다"는 새 구현(nil 생략)과 모순 없음 — 기존 계약 유지 확인.
- require_login의 setup 리다이렉트는 기본 302(기존 로그인 가드와 동일 패턴) — Turbo 폼 제출도 302 추적에 문제 없음, 성공 303 규약 대상 아님.
- PRD v0.4(F1·9.1·9.5·10.1·10.1.1·F4 수집 항목·14·16·17·19장)와 AGENTS.md 서술이 코드와 일치. Batch R 때 지적 3건(CheckConnectionService 예외·368 분류·계정 유형 문구)은 이번 변경과 무관 — 반복 지적 없음.
- 2단계 F4에서 쓸 호출부 없음(구현 기록과 일치) — `since:`·`until_ts:` 경계(하루 여유)는 PRD 10.1.1에 기재돼 있어 설계 시 적용 몫.

## 처리 방침 (오케스트레이터)

| # | 경고 | 처리 |
|:---|:---|:---|
| 1 | 세션 create의 관리자 없음 미처리 | **수정(Phase 6)** — `SessionsController#create` 첫 줄에 관리자 없음 가드(`new_setup_path`로 303) 추가. 테스트 `POST /session without any operator redirects to setup instead of rendering the login form` 추가 |
| 2 | 관리자 없음 POST·logout 테스트 격차 | **수정(Phase 7)** — `login_required_test`에 보호 POST(설정 화면 이동·잡 큐 0건·연결 행 0)·logout 2-hop 테스트 추가 |

- 반영 뒤 최종 게이트(오케스트레이터 직접 실행): RuboCop 69파일 0위반 · zeitwerk OK · `bin/rails test` 194 runs, 917 assertions, 0 failures, 0 errors · Brakeman 0경고
