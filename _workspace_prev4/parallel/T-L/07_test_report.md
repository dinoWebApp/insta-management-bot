# T-L 말투 학습 도메인 테스트 보고 (Batch B · 7-P · 2026-12-11)

## ① 만든 파일과 테스트 수

| 파일 | 테스트 수 |
|---|---|
| `test/models/tone_example_test.rb` (신규) | 5 |
| `test/models/bot_setting_test.rb` (기존에 추가만) | +5 |
| `test/services/tone_learnings/build_examples_service_test.rb` (신규) | 10 |
| `test/services/tone_learnings/generate_profile_service_test.rb` (신규) | 11 |
| `test/jobs/learn_tone_job_test.rb` (신규) | 14 |
| `test/queries/tone_learnings/summary_query_test.rb` (신규) | 5 |

합계 50개 테스트. 외부 API 실호출 0건 — BuildExamples·GenerateProfile은 가짜 클라이언트 주입, LearnToneJob은 WebMock 스텁(`stub_instagram`·`stub_z_ai`), `ENV["ZAI_API_KEY"]`는 가짜 값(setup에서 넣고 teardown에서 복원).

## ② Rule ID별 커버리지

| Rule ID / 기준 | 정상 | 경계 | 예외 |
|---|---|---|---|
| LRN-001 (계정주인 대댓글만) | 쌍 생성·내용·시각·대댓글 3개=3쌍 | — | 방문자 대댓글·자문자답·빈 본문 제외 |
| LRN-002 (봇 답글 제외) | — | — | author_kind 'bot' 제외 + 새로고침이 author_kind를 덮지 않음 |
| 17장 #13 (삭제 행 제외) | 남는 쌍 1개 | — | deleted_on_instagram 대댓글·상위 댓글 각각 제외 |
| LRN-004 (10쌍 미만) | 10쌍 false | 9쌍 true (SummaryQuery) | 쌍 0 → AI 미호출, failed/no_examples |
| LRN-006 (실행 시점·중복 방지) | 성공 상태·학습 시각·게시글 수 | 10분 경계(정확히 10분=대기, 초과=진행) | 진행 중 중복 실행 무시(상태 불변) |
| LRN-007 (12쌍 참조) | 15쌍 → 최신순 12쌍 | — | — |
| LRN-008 (프로필 유지) | — | — | 생성 실패 시 예시만 갱신·이전 프로필 유지 |
| LRN-009 (최근 30개) | media_list limit 30·since nil | — | 범위 밖 게시글 쌍 제외 |
| PRD 10.2 (프로필 생성) | 7줄 텍스트·모델·max_tokens 4000·펜스 JSON | 최신 50쌍·본문 500자 | 키 누락·빈 값·비JSON·배열·0쌍 → ResponseError |
| SEC-004 (비노출) | — | — | 토큰·API 키·요청 본문·next URL 토큰 미로그 |
| SEC-005 (아이디 미포함) | @멘션 → '@아이디' 치환 | — | 작성자 아이디 미포함 |
| GEN-010·012 (재시도) | — | — | 한도·Z.ai 일시·Instagram 일시 = 1회 재시도 / 인증·잔액·민감·잘못된 요청·응답·키 미등록 = 즉시 실패 (실패 코드 매핑 전표 14종 포함) |
| ACC-005 (연결 끊김) | — | — | 토큰 무효 → failed/connection_broken, Paused·ConnectionBroken 전파 |
| 11.2 (ToneExample 모델) | presence·유일성·newest_first(동률 id desc) | — | 삭제 전파(source_comment → 쌍) |
| 11.2·9.5 (BotSetting 학습 상태) | start/finish/fail, display_state 5종 | stale 9분 vs 10분+1초 | learning_state 허용 값 밖 검증 |

## ③ 실행 결과

```
62 runs, 293 assertions, 3 failures, 0 errors   (bot_setting_test 기존분 포함)
bin/rubocop — 6 files, no offenses
```

실패 3건 모두 아래 '발견한 앱 결함'에 해당하는 재시도 테스트(올바른 동작을 단언) — 테스트 오류가 아니라 코드 버그.

## ④ 발견한 앱 결함

**[결함 1 · GEN-010/GEN-012 위반] `app/jobs/learn_tone_job.rb` — 재시도 대상 오류가 `rescue StandardError`에 흡수되어 재시도가 한 번도 일어나지 않는다**

- 위치: `perform`의 `rescue StandardError => error`(fail_learning 호출) 분기.
- 재현: 연결 + 학습 데이터 1쌍 스텁, Z.ai 스텁 `status 429 / code "1302"`(RateLimitError) → `LearnToneJob.perform_now` → 기대: 상태 `running` + `assert_enqueued_with(job: LearnToneJob, wait: 30.seconds)` 1건. 실제: 즉시 `failed/ai_rate_limited`, 큐에 재시도 없음. `ZAi::TransientError`(500/1200)와 `Instagram::TransientError`(media 타임아웃)도 동일.
- 원인: Ruby rescue는 위에서부터 매칭되므로 `RateLimitError`·`TransientError`는 명시적 rescue 목록에 없어 마지막 `rescue StandardError`가 받는다 — `retry_on`의 `rescue_from`은 예외가 perform 바깥으로 나가야 동작하는데 나가지 않는다. 주석("재시도 대상은 rescue하지 않는다")과 동작이 어긋난다.
- 수정 제안: perform 내에서 재시도 3종(`ZAi::RateLimitError`·`ZAi::TransientError`·`Instagram::TransientError`)을 `raise`로 재던지는 rescue 절을 `rescue StandardError` 앞에 추가(`VerifyConnectionJob`의 `rescue Instagram::TransientError; raise` 패턴과 동일).
- 영향: 3개 실패 테스트가 수정 뒤 통과되는 형태로 작성돼 있다(`test/jobs/learn_tone_job_test.rb`의 "Z.ai 한도 초과는 …", "Z.ai 일시 오류는 …", "Instagram 일시 오류는 …").

## ⑤ 커버하지 못한 항목

- 잡의 실제 큐 재시도 실행(E2E): 결함 1로 재시도가 발생하지 않아, "재시도 실행(2차)까지 실패 시 실패 코드 마감"은 deserialized 잡의 `fail_learning(error)` 직접 호출 대신 `failure_code` 전표 테스트로 확인했다. 결함 수정 뒤 3개 테스트가 이 경로를 실제로 검증한다.
- Z.ai 오류 코드 전표의 일부(1305·1308·1200·1230·1234 등)는 `ZAi::ClientTest`가 담당하는 것으로 보고 코드→클래스 매핑 수준(1302·500·1001·1113·1301·1214)만 확인했다.
- `recurring.yml` 주 1회 스케줄(LRN-006)·'다시 학습' 라우트는 화면·설정 도메인(T-INT·4단계) 범위라 제외했다.
