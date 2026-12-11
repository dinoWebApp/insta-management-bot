# ZAI-CRED 리뷰 기록 (2026-12-11)

## 판정: APPROVED (BLOCKER 0 · CRITICAL 0 · MINOR 2 · SUGGEST 2)

## 검증한 것
- `git diff` 전부(app 2·test 2·PRD v0.6·AGENTS.md·credentials.yml.enc)와 1-hop 호출부(`GenerateProfileService` 기본 `client`).
- Rails 8.1.4.1 `EncryptedConfiguration` 소스 확인 — `config`는 `@config`에 파일 파싱을 메모이즈, `dig`는 `@options` 파생 트리를 거침. `@options = nil`은 변경된 `@config`에서 재파생만 하고 파일을 다시 읽지 않으므로 주입이 보존되고 원본 키가 흘러들지 않는다. 테스트 주입 기법은 원리상 정확.
- RAILS_ENV=test runner 실증(값 미출력, 키 이름·길이만): test env에서도 `config/credentials.yml.enc`가 읽히고 `z_ai.api_key` 존재(길이 49 — 브리핑 일치). 주입 후 `dig`·`ZAi::Client.api_key` 모두 PERSISTED, 빈 문자열이면 `configured?` false, 복원 후 길이 일치.
- 대상 테스트(`tmp/rt.sh` 직렬화): client_test + learn_tone_job_test — 33 runs, 149 assertions, 0 failures. 실행 직후 `log/test.log`에 49자 Bearer 토큰 0건 — 최종 상태에서 실제 키 로그 유출 재발 없음(사건 (a) 실증).
- repo 전체 grep: `ZAI_API_KEY`는 app/test/config 0건. 남는 곳은 progress.json(도메인명·기록)과 AGENTS.md·PRD.md(계약·이력 서술)뿐 — 허용 범위.
- `config/master.key`는 gitignore(`/config/*.key`)·비추적, `config/credentials.yml.enc`만 추적. `log/*` gitignore, 기존 로그에 키 잔존 0건(사건 폐기 확인).
- 운영 코드 예외·로그 경로(사건 (b)): `z_ai.rb` `Error.from_response`는 응답 본문의 `error.message`만 취하고 키·요청 헤더를 담지 않는다. `Client`의 TransientError는 `e.class.name`만, `log_safe`는 model/request_id/http_status/elapsed만 기록. credentials 읽기 변경은 예외 메시지 내용과 무관 — Batch B의 마스킹 결론 유지.
- 기존 단언 의미 보존: SEC-004 로그 비노출(learn_tone_job_test 278·client_test 151), GEN-010·012 재시도 단언(129·158·173·187·200·255), LRN-008(72), ai_key_missing 재시도 없음(228). FAKE_ZAI_KEY는 가짜 키만 사용.

## 하지 않은 것
- credentials.yml.enc 복호화 값 출력(금지 — 키 이름·길이만 확인), 전체 게이트(오케스트레이터 378 runs 통과 보고에 의존), 운영 배포 동작, 외부 API 실호출(PRD 12.6).

## 지적 목록

### BLOCKER / CRITICAL
없음.

### MINOR
1. `test/jobs/learn_tone_job_test.rb:12-14` — SEC-004 예방. setup의 `credentials.config` 접근이 실제 credentials 전체를 테스트 프로세스 메모리(@config)에 로드한다. 현재는 FAKE 키 대입이 파일 내 최초 credentials 참조이고 모든 스텁에 앞서므로 실제 키가 요청에 쓰이는 경로는 없다. 그러나 test env에 운영용 credentials가 상주하는 구조는 남는다 — 이 파일에서 setup 이전에 credentials 참조·WebMock 미스텁이 생기면 사건(덤프 유출)과 동일 경로가 재열린다. 완화 제안: `config/credentials/test.yml.enc`에 더미 `z_ai.api_key`를 두면 테스트 env가 실제 키를 아예 읽지 않고 주입 수요 자체가 줄어든다(다음 배치 공유 파일 변경 시 검토).
2. `_workspace/parallel/ZAI-CRED/03_implementation.md` — 사건 기록 누락(브리핑 (c)). 주입 방식 수정 전 중간 실행에서 실제 키가 WebMock 예외 덤프(Authorization 헤더 포함)로 `log/test.log`에 기록됐다가 폐기된 사건이 구현 기록에 없다. 값 기록은 금지지만 원인·조치·예방(값 없이)은 기록할 가치가 있다 — 같은 credentials 주입 방식을 쓰는 다음 배치의 재발 방지 맥락이 된다. (조치 완료 상태: 최종 코드 재실행 + 로그 폐기로 잔존 0건 본 리뷰가 재확인)

### SUGGEST
3. `app/services/tone_learnings.rb:35` — LRN-008 문구. 백틱("`bin/rails credentials:edit`")이 화면에 literal로 보인다(learning_error_message 렌더링은 4단계 예정, plain text). 다른 FAILURE_MESSAGES는 마크업 없는 평문 — 통일 권장. 또한 운영은 "등록 뒤 재배포"(PRD 10.2 v0.6)인데 문구에 재배포 언급이 없어 운영자가 서버에서 edit하려 할 수 있다. "배포 전 credentials에 등록한 뒤 재배포"로 다듬으면 절차가 완전해진다.
4. `test/services/z_ai/client_test.rb:173` — `configured?` true 경로(키 등록 시) 단언 부재. 4단계 봇 켜기 판정(RPL-014·LRN-005)이 쓸 인터페이스라 FAKE 주입 상태의 true 단언을 추가하면 계약이 테스트로 박힌다. (구현 기록에 조건부 판단 명시돼 있음 — 본 리뷰에서 runner로 동작은 확인)

## 브리핑 질문에 대한 답
- (a) 최종 상태에서 재발 여지: 실행 경로상 없음 — 실제 키를 다루는 테스트 경로 0건(주입이 최초 참조이고 검증 후 로그 0건). 구조적 잔여 위험은 MINOR 1로 남김.
- (b) 운영 코드 예외·로그 경로: 토큰·키를 담지 않는다 — `z_ai.rb`·`client.rb` 마스킹 결론 유지, credentials 변경과의 상호작용 없음.
- (c) 사건 기록: 03_implementation.md에 없다 — MINOR 2로 기록 요청(값 없이 원인·조치·예방).

---

## 오케스트레이터 수정분 (2026-12-11)

- MINOR 2 → 반영: 사건(중간 실행 실제 키 덤프→폐기)의 원인·조치·예방을 `03_implementation.md`에 기록.
- SUGGEST 4 → 반영: `client_test.rb`에 "credentials에 z_ai.api_key가 있으면 configured?가 true다 (10.2)" 테스트 추가(같은 주입·복원 관용법).
- MINOR 1(테스트용 분리 credentials)·SUGGEST 3(문구 재배포 절차) → 후속. 즉시 수정하지 않은 이유: 전자는 credentials 구조 변경(별도 배치 몫), 후자는 운영 전환(4~5단계) 때 문구를 다시 볼 사안이다.
- 수정 뒤 검증: 대상 테스트 재실행 전체 게이트와 동일 통과(아래 오케스트레이터 게이트 기록 참조).
