# 07_test_report.md — Batch B(2단계) 테스트 결과 (2026-12-11, 리뷰 수정 뒤 최종)

## 전체 게이트(최종 — 리뷰 수정·재리뷰 뒤 재실행)

| 항목 | 결과 |
|:---|:---|
| `bin/rails test` | **378 runs · 1,809 assertions · 0 failures · 0 errors · 0 skips** (1단계 종료 시점 194 runs·917 assertions → +184개) |
| `bin/rubocop` | 112 files inspected, no offenses |
| `bin/rails zeitwerk:check` | All is good! |
| `bin/brakeman` | No warnings found |

영역별(합계 378): models 88(323 assertions) · services 171(760) · jobs 34(173) · queries 11(39) · controllers 40(288) · integration 28(204) · helpers 6(22). 이번 배치에서 테스트 파일 18개를 새로 두고 2개(`verify_connection_job_test.rb`·`bot_setting_test.rb`)를 보강했다.

## 병렬 테스트 3분할 (Phase 7-P — tester-lite 3명, 실행은 `tmp/rt.sh`로 직렬)

| 태스크 | 파일 | 규모 | 비고 |
|:---|:---|:---|:---|
| T-C 수집 | `test/models/{instagram_post,instagram_comment,collection_state}_test.rb`, `test/services/comment_collections/*_test.rb`(4), `test/jobs/collect_comments_job_test.rb`, `test/queries/comment_collections/status_query_test.rb` | 87 runs · 385 assertions | 앱 결함 없음 |
| T-L 학습 | `test/models/tone_example_test.rb`, `test/models/bot_setting_test.rb`(+5), `test/services/tone_learnings/*_test.rb`(2), `test/jobs/learn_tone_job_test.rb`, `test/queries/tone_learnings/summary_query_test.rb` | 50개 추가(파일군 62 runs · 304 assertions) | **앱 결함 1건 발견** → 수정 뒤 통과 |
| T-INT 화면·통합 | `test/controllers/tone_learnings_controller_test.rb`, `test/controllers/instagram_connections_controller_test.rb`(변경 없음), `test/integration/tone_learning_flow_test.rb`(21), `test/helpers/*_test.rb`(2), `test/jobs/verify_connection_job_test.rb`(+3) | 82 runs · 538 assertions(기존 포함) | 기존 테스트는 변경 없음(추가만) |

- 세 테스터 모두 테스트마다 Rule ID를 주석으로 붙였고 외부 API 실호출은 0건이다(가짜 클라이언트 주입 + WebMock 스텁, `ENV["ZAI_API_KEY"]`는 가짜 값으로 setup/teardown 복원)
- 공유 테스트 인프라: `test/support/collection_test_data.rb`(데이터 빌더·응답 빌더·`FakeCollectionClient`·`FakeZAiClient`·`profile_json`), 빈 픽스처 4개(`instagram_posts`·`instagram_comments`·`collection_states`·`tone_examples`)

## 리뷰 수정으로 추가된 테스트 (Phase 6 — 364 runs → 378 runs)

| 리뷰 지적 | 추가된 테스트 |
|:---|:---|
| M1 대댓글 상한 넘은 대댓글의 삭제 오탐 | 스레드 단위 삭제 표시 4건 — 묶음만으로 끝난 스레드, 이어 보기로 끝까지 본 스레드, 상한으로 끝까지 보지 못한 스레드는 표시하지 않음, 멈춘 페이지(`scan_post_service_test.rb`) |
| M2 학습·수집 동시 실행 | 수집 주기가 잠금을 쥔 게시글은 건너뛴다(`busy_posts`), 게시글마다 잠금을 얻고 놓는다(`sync_recent_posts_service_test.rb`). 저장 경합(`RecordNotUnique`·`RecordInvalid`)은 재조회·갱신 경로 테스트로 고정 |
| MINOR 1 잠금 해제 | 내가 찍은 잠금만 놓는다 2건(`collection_state_test.rb`) |
| MINOR 2 API 댓글 수 없는 게시글 | 값 모름은 변경 조회 대상이 아니다(`instagram_post_test.rb`) |
| MINOR 3 작성 시각 없는 쌍 | 그 쌍만 제외하고 나머지 쌍은 만든다(`build_examples_service_test.rb`) |
| MINOR 4 학습 선점 · MINOR 5 오류 연결 | 스킵 시 API·AI 미호출 2건, 오류 연결이면 호출 없이 `connection_broken`(`learn_tone_job_test.rb`) |
| 커버리지 구멍 | capped 변경 조회 → 이어 보기 완료 → 댓글 수 비움 → 변경 조회 재개(`scan_post_service_test.rb`) |
| 재리뷰 MINOR(학습 잠금 시각 노화) — 오케스트레이터가 수정 | 학습 시작 뒤 10분이 지나도 게시글별 잠금은 그때의 시각으로 찍힌다(`sync_recent_posts_service_test.rb`) |

## 테스트가 찾아 고친 앱 결함

| 결함 | 발견 | 수정 |
|:---|:---|:---|
| `LearnToneJob`의 마지막 `rescue StandardError`가 재시도 대상 오류(Z.ai 한도·일시, Instagram 일시)를 삼켜 `retry_on`(30초 뒤 1회)이 한 번도 동작하지 않음(GEN-010·GEN-012, PRD 10.3 위반) | T-L — 실패 테스트 3건으로 재현 | 재시도 대상을 다시 던지는 `rescue` 절을 `rescue StandardError` 앞에 추가(`VerifyConnectionJob`과 같은 패턴) |

원인은 오케스트레이터 브리핑이 그 절을 빠뜨린 것이다. 교훈을 AGENTS.md 재시도 항목에 반영했다.

## 테스트 단계 이전에 스모크로 찾아 고친 결함 (회귀 테스트로 굳힘)

| 결함 | 발견 경로 | 회귀 테스트 |
|:---|:---|:---|
| 대댓글 묶음(`replies.data`)을 통째로 저장하지 않음 | F2 코드 대조 | T-C "최상위 댓글과 함께 오는 대댓글 묶음을 상위 댓글과 연결해 저장한다" |
| 마지막 페이지에서 반복이 끝나지 않아 첫 페이지를 페이지 상한까지 재호출 | F2 스모크(`tmp/smoke_f2.rb`) | T-C "마지막 페이지(다음 커서 없음)에서 첫 페이지를 반복 호출하지 않는다" |
| 키워드 전용 모델 메서드를 위치 인자로 호출(`ArgumentError`) 4건 — `SyncRecentPostsService` 2건, F1의 `SummaryQuery`·`StatusQuery` 2건 | F2 스모크·통합 게이트·전체 검색 | 각 서비스·Query 테스트가 통합 경로로 함께 검증 |

## 스모크 검증(테스트 환경·가짜 응답 — 외부 호출 0건)

- `tmp/smoke_f2.rb`: 조회 코어 38개 확인(대상 기간·스토리 제외, 변경 조회 조기 멈춤, 묶음·이어 보기 저장, 여러 주기 새로고침·삭제 표시, 게시글별 실패 격리, 한도 초과 멈춤, 토큰 교체 시 끊지 않음, `paging.next` 미저장)
- `tmp/smoke_stage2.rb`: 진짜 클라이언트·잡 + WebMock 33개 확인(수집 주기 전 흐름·한도·3회 연속 실패·연결 확인 요청, 학습 성공·실패·LRN-008, SEC-005 멘션 치환·아이디 미전송, 연결 검사 통과 뒤 학습 잡 큐잉)
- 실행 검증(서버 3100): `_workspace/08_run_report.md`

## Rule ID 커버리지

| Rule ID | 범위 | 테스트 |
|:---|:---|:---|
| COL-001~009 · 8.3 상태 | 수집 전체(봇 꺼짐 수집, 중복 저장 금지, 대상 기간, 한도 멈춤·재개, 지연 판정, 페이지 상한, 변경·새로고침 조회, 게시글별 실패 격리, 3회 연속 실패·연결 확인 요청) | T-C (T-INT: 상태 상자) |
| LRN-001·002·004·006·007·008·009 | 쌍 추출·봇 답글 제외·쌍 0이면 AI 호출 안 함·중복 실행 방지·참조 예시 12쌍·프로필 실패 시 이전 프로필 유지·최근 30개 범위 | T-L (T-INT: LRN-004 안내 문구, LRN-006 버튼·연결 검사 뒤 큐잉) |
| GEN-010·GEN-012 · PRD 10.3 | 재시도 1회·대상 오류만·재시도 뒤 실패 기록 | T-L |
| SEC-001 | `POST /tone_learning` 로그인 필요 | T-INT |
| SEC-004 | `paging.next` URL·토큰 미저장, 로그에 요청·응답 본문 없음, 화면에 토큰 없음 | T-C · T-L |
| SEC-005 | AI 요청에 방문자 아이디 미포함, `@멘션` → `@아이디` | T-L |
| ACC-005 · ACC-007 · RPL-010 | 연결 오류면 API 호출 없음, 토큰 무효·계정 제한 시 봇 정지, 교체된 토큰은 끊지 않음 | T-C |
| DSH-003 · DSH-004 · 9.5 | 카드 구성·순서, 조치 상자 조건, 학습 전 안내, 자동 새로고침, HTML 이스케이프 | T-INT |

## 커버하지 못한 것

- **위조 방지(CSRF)가 켜진 요청**: 테스트 환경은 Rails 기본값으로 꺼져 있어(`config/environments/test.rb`) 테스트는 토큰 없이 요청한다. 토큰이 있어야 하고 없으면 422인지는 실행 검증(`tmp/phase8_csrf.rb`)에서만 확인했다 — 후속으로 통합 테스트 1~2건을 두는 것을 제안한다.
- 운영 주기 작업(`config/recurring.yml` — 매분 수집·주 1회 학습): 운영(Solid Queue) 배포 뒤에만 돈다
- 실제 API 응답 형태(PRD 14장 #8~#11 — 대댓글 묶음 잘림·최신순 정렬·숨긴 댓글·게시물 유형 값·수집 소요 시간): 운영자 실계정 확인 몫
- 브라우저 시스템 테스트(자동 새로고침의 실제 재요청): `test/system`이 없어 CI가 건너뛴다
- 다음 단계 몫: LRN-003·005(말투 가이드·봇 켜기 — 3·4단계), RPL 전체(3단계), 말투 가이드 입력 창(4단계)
