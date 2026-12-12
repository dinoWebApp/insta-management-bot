# F5 — Batch D 후속 CI-FIX 기록 (2026-12-12)

Batch D(4단계) 파형은 F7·F8·F9뿐이라 F5 파일이 없어 이후속 수정 기록을 여기 생성했다.

## CI-FIX (2026-12-12)

- 결함(CI 전용): `app/services/reply_generations/regenerate_reply_service.rb`의 기본 인자 `client: ZAi::Client.new`가 초기화 시점에 평가돼, 재생성 불가 상태(GEN-011 거부) 검사 전에 Z.ai 키를 요구 — CI(credentials 키 없음)에서 `test/controllers/comment_inboxes_controller_test.rb:253`가 `ZAi::ConfigurationError`. 로컬은 실제 키가 있어 미발생.
- 수정: 기본 인자 `client: nil`로 변경, `call`에서 재생성 가능 검사와 active 충돌 검사 통과 뒤 `GenerateReplyService.new(setting: @setting, client: @client || ZAi::Client.new, now: @now)`로 지연 생성. 효과: 불가한 작업은 키 유무와 무관하게 거부 사유 반환(제품적으로도 올바름 — 불가한 작업에 AI 키를 요구하지 않는다).
- 회귀 테스트 1건 추가(`test/services/reply_generations/regenerate_reply_service_test.rb`): 키 미설정 상태에서 서비스 생성 예외 없음 + posted `call` → "다시 생성할 수 없는 상태입니다" 거부(WebMock 전역 차단 하 외부 호출 미발생 — NetConnectNotAllowed 미발생 단언은 차단 자체가 보장). 기존 ScriptedZAiClient 주입 테스트 전부 유지.
- 검증: `test/services/reply_generations` + 댓글함 컨트롤러 + 생성 잡 — **70 runs, 284 assertions, 0 failures** · `bin/rubocop app/services/reply_generations` 0 위반.
- CI 조건 재현: `RAILS_MASTER_KEY=wrong-value`는 부팅 즉시 MessageEncryptor 키 길이 ArgumentError(복호화 경로 도달 전 — CI와 다른 조건)라 사용 불가. CI 실제 조건(키 미설정 `env -u RAILS_MASTER_KEY RAILS_ENV=test`)으로 재현 — 댓글함 24 runs·재생성 43 runs 전부 0 failures(수정 전에는 ConfigurationError가 나던 경로).
