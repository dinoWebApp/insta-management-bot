# 01_plan.md — Batch V (2026-12-11)

- 요청: 2026-12-11 운영자 실계정 연결 결과를 문서와 코드에 반영하고, 최초 접속 결함을 고친다
- 모드: 절약(developer-lite·reviewer-lite·tester-lite) · 규모: **Full**(변경 파일 3개 이상)
- 파이프라인 순서(계약 변경이 있어 Batch R과 같은 순서): `2 → 3 → 7(테스트 재작성·추가) → 4 → 5 → 6? → 7? → 8 → 9`

## 실연결로 확인된 사실 (운영자의 실제 계정 — 공개 저장소에는 계정명을 적지 않음, 개발 모드 앱, v27.0)

- 연결 검사 3단계(계정·게시글·댓글) 통과, '지금 확인' 성공 → PRD 14장 #1·#4 확인
- 게시글 `caption`(1,224·219·814자)·`media_product_type`(`FEED`) 조회됨 → PRD 14장 #5 해결, 17장 #11 결정(캡션을 게시글 맥락으로 쓴다)
- `GET /{계정ID}/media`의 `since`·`until`(유닉스 초) 적용됨 — since 이후 글만, until 이전 글만 반환(경계 포함 여부는 확인 안 함)
- `GET /debug_token`은 시스템 사용자 토큰을 `access_token`으로 쓸 수 없음(`#100`) → PRD 14장 #2(토큰 만료)은 대시보드 구성 미리보기로 확인(미확인 유지)
- PRD 14장 #3(계정 유형 오류 문구)·#6(숨긴·삭제한 댓글에 대댓글 등록 오류)은 후속 단계에서 확인
- 인스타그램 '앱 및 웹사이트'에 '테스터 초대' 탭이 보이지 않아 운영자가 막힘(대기 중 초대가 있을 때만 탭이 생김) → F2 안내 보강
- 개발 환경(`bin/dev`)은 잡 어댑터 `:async` — 주기 작업이 돌지 않으므로 주기 연결 확인은 운영에서 확인

## 작업 범위

| # | 내용 | 대상 파일 | Rule ID | PRD 절(행) |
|:---|:---|:---|:---|:---|
| 1 | 문서 현행화(PRD v0.4) | `PRD.md` | — | F1 L166–192, F2 L194–235(L203), F4 L269, 10.1 L569–613(L578), 10.1.1 L615–645(L633), 14장 L871–897, 15.1 L901–909, 16장 L928–962(L935), 17장 L964–980 |
| 2 | 문서 현행화(가이드·스킬 색인) | `AGENTS.md`, `.zcode/skills/insta-management-bot-orchestrator/SKILL.md` | — | — |
| 3 | `MEDIA_FIELDS`에 `caption`·`media_product_type` 추가, `media_list`에 `since:`·`until_ts:` 인자 추가(`until`은 Ruby 예약어 — 구현 중 확정, API 매개변수는 `until`) | `app/services/instagram/client.rb` | COL-003, SEC-006 | 10.1.1 |
| 4 | 최초 접속 결함: 관리자가 없으면 로그인이 필요한 화면과 로그인 화면은 최초 설정 화면(`/setup/new`)으로 보낸다 | `app/controllers/concerns/authentication.rb`, `app/controllers/sessions_controller.rb` | SEC-001, SEC-002 | F1 L172·L184, 19.1 |
| 5 | 연결 절차 안내 보강(테스터 초대 탭은 대기 중 초대가 있을 때만 표시, PC 웹 권장) | `app/views/instagram_connections/_setup_guide.html.erb` | DSH-004 | F2 L203, 9.5 |
| 6 | 테스트 재작성·추가 | `test/services/instagram/client_test.rb`, `test/support/external_api_stubs.rb`, `test/controllers/sessions_controller_test.rb`, `test/controllers/setups_controller_test.rb`, `test/integration/login_required_test.rb`, `test/controllers/instagram_connections_controller_test.rb` | SEC-001, SEC-002, COL-003 | — |

## 4번 설계(확정안)

- `require_login`: 로그인하지 않은 요청에서 `Operator.none?`이면 `new_setup_path`로, 아니면 기존대로 `login_path`로 보낸다(알림 문구는 로그인으로 갈 때만)
- `SessionsController#new`: `Operator.none?`이면 `new_setup_path`로 보낸다(`/login`을 바로 열어도 계정 만들기 화면에 닿는다)
- `SetupsController`의 "관리자가 있으면 로그인으로" 규칙은 그대로라 순환하지 않는다(SEC-002)
- 마이그레이션·라우트 변경 없음

## 위임 계획

- D1(developer-lite): 3·4·5번 코드만(테스트 파일 금지), 정적 검증 선통과 후 반환
- T1(tester-lite): 6번 테스트 재작성·추가, 전체 스위트 실행(직렬)
- R1(reviewer-lite): 변경 전체 읽기 전용 리뷰(1-hop)

## 모호점·운영자 확인 필요

- 테스터 초대를 실제로 어디서 수락했는지(인스타 웹/앱) — 답변되면 5번·F2 L203 문구에 반영, 없으면 공식 문서 경로와 "탭은 대기 중 초대가 있을 때만 표시"만 적는다
- 토큰 만료 설정(대시보드 구성 미리보기) — 답변될 때까지 PRD 14장 #2는 미확인으로 둔다

## 제약(브리핑 필수)

- 운영자의 로컬 개발 DB(`storage/development.sqlite3`)에 실제 운영자 계정과 실제 연결(암호화된 토큰)이 있다 — 초기화·삭제·수정·마이그레이션 금지, 이 배치에 마이그레이션 없음
- 개발 DB의 토큰으로 외부 API를 호출하지 않는다. 검증은 테스트 환경의 가짜 응답으로만 한다(PRD 12.6, SEC-004)
- 운영자의 개발 서버(`bin/dev`, 3000 포트)는 종료하지 않는다. 실행 검증 서버는 3100 포트
- 테스트는 직렬로 한 번에 하나만 실행, 산출물에 토큰·사설 주소·개인 경로를 적지 않는다(공개 저장소)

## 검증

- Phase 4: `bin/rubocop` 0 · `bin/rails zeitwerk:check` · `bin/rails test` 전부 통과
- Phase 8: 테스트 환경 서버(3100)에서 ① 관리자 없음 → `/`·`/login`이 `/setup/new`로 이동 ② 계정 만든 뒤 → `/login` 정상 ③ 연결 절차 안내 문구 — 실호출 0건 로그 스캔
