# ZAI-CRED 구현 기록 (2026-12-11)

## 변경 요약
- `app/services/z_ai/client.rb` — `ZAi::Client.api_key`를 `ENV["ZAI_API_KEY"]` → `Rails.application.credentials.dig(:z_ai, :api_key)`로 교체(ENV 폴백 없음). 클래스 주석에 키 출처 한 줄 추가. `configured?`·`initialize(api_key:)`·`ConfigurationError` 메시지 유지.
- `app/services/tone_learnings.rb` — `FAILURE_MESSAGES["ai_key_missing"]` 문구를 credentials 안내(`bin/rails credentials:edit` → `z_ai.api_key`)로 교체. 키·코드 구조 유지(LRN-008).
- `test/services/z_ai/client_test.rb` — configured? false 테스트를 credentials 주입으로 재작성(이름: "credentials에 z_ai.api_key가 없으면 configured?가 false다 (10.2)").
- `test/jobs/learn_tone_job_test.rb` — setup/teardown·키 없음 테스트를 credentials 주입으로 교체. FAKE_ZAI_KEY·SEC-004 로그 단언 유지.

## 중요 발견 (브리핑 방식 수정 사항)
Rails 8.1의 `credentials.dig`는 `delegate_missing_to :options`이며 `@options`는 `config`에서 별도 메모이즈된다 — `credentials.config[:z_ai] = ...` 대입만으로는 dig에 반영되지 않음(rails runner로 재현 확인). 테스트에서는 config 대입 뒤 `credentials.instance_variable_set(:@options, nil)`으로 재구성해 반영했다. 복구도 config 원복 + `@options` nil로 처리(다음 참조 시 원본에서 재구성).

## 테스트 결과
- 대상 테스트(client_test + learn_tone_job_test + tone_learnings/ + tone_learning_flow_test): **75 runs, 395 assertions, 0 failures, 0 errors**
- `bin/rails zeitwerk:check` — All is good
- `bin/rubocop` — 112 files, no offenses

## grep 확인
- `grep -rn "ZAI_API_KEY" app/ test/` — **0건**(app·test 모두). 화이트리스트 밖 발견 없음.

## 주의 사항
- 운영 배포 시 credentials에 `z_ai.api_key` 등록이 필요(PRD 10.2 v0.6 — 오케스트레이터 몫).
- client_test의 기존 "credentials에 키가 있을 때 configured? true" 테스트는 파일에 없었음(추가하지 않음 — 브리핑의 조건부 지시).
- 테스트 의미 변화 없음: 기존 단언은 주입 경로만 교체(가짜 키 값·SEC-004 로그 비노출 단언·재시도 단언 모두 동일).

## 유출 사건 기록 (오케스트레이터 보강 — 2026-12-11 리뷰 MINOR 2 반영)

- **무엇**: 구현 중간(주입 방식을 고치기 전)의 테스트 실행에서 `credentials.config` 대입만으로는 `dig`에 반영되지 않아(`@options` 별도 메모이즈) 테스트가 잠시 credentials의 실제 키(49자)를 사용했다. `LearnToneJob` 테스트의 요청이 WebMock에 막히며 `WebMock::NetConnectNotAllowedError` 예외 덤프(Authorization 헤더 포함)가 잡 오류 로그로 log/test.log에 8행 기록됐다(4회 × 요청 헤더 2행).
- **조치**: log/test.log 폐기(gitignored 파일 — 저장소·커밋에는 없었다) → 최종 코드로 대상 테스트 4파일 재실행(75 runs 395 assertions 0 failure) → fresh test.log에서 실제 키 0건 재확인. 리뷰어도 테스트 실행 직후 Bearer 토큰 0건을 독립 확인.
- **예방**: 테스트는 가짜 키만 주입하는 것이 원칙이고 최종 테스트는 그렇게 되어 있다. credentials에 실제 키가 등록된 뒤 테스트를 돌릴 때 주입이 어긋나면 WebMock 예외 덤프를 통해 실제 키가 로그로 갈 수 있다는 점을 이 기록으로 남긴다(후속 완화: 리뷰 MINOR 1 — 테스트용 분리 credentials `config/credentials/test.yml.enc`).

## 리뷰 결과와 수정분 (오케스트레이터, 2026-12-11)

- 판정: **APPROVED** (MINOR 2·SUGGEST 2 — `_workspace/parallel/ZAI-CRED/05_review.md`)
- 바로 반영: MINOR 2(이 사건 기록 — 위 절) · SUGGEST 4(client_test에 "credentials에 z_ai.api_key가 있으면 configured?가 true다 (10.2)" 테스트 추가 — 4단계 RPL-014 봇 켜기 판정 대비)
- 후속으로 남김: MINOR 1(테스트용 분리 credentials) · SUGGEST 3(ai_key_missing 문구에 운영 재배포 절차 덧붙임 — 4단계 운영 전환 때 재검토)
