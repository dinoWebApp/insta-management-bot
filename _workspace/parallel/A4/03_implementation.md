# A4 — Z.ai 클라이언트 구현 (Parallel 3-P wave 1)

## 생성 파일
- `app/services/z_ai/error.rb` — module ZAi + 오류 클래스 9종 + `Error.from_response`
- `app/services/z_ai/result.rb` — `ZAi::Result = Struct.new(:content, :finish_reason, :usage, :raw, keyword_init: true)`
- `app/services/z_ai/client.rb` — `ZAi::Client` (순수 라이브러리: net/http·json·uri만 사용)

## 공개 메서드 시그니처
- `ZAi::Client.api_key` → `ENV["ZAI_API_KEY"]`
- `ZAi::Client.configured?` → 키 존재 여부
- `ZAi::Client.new(api_key: self.class.api_key)` — 키 빈 값이면 `ZAi::ConfigurationError`
- `ZAi::Client#chat_json(model:, system:, user:, max_tokens:, request_id: nil, temperature: nil)` → `ZAi::Result`
- `ZAi::Error.from_response(http_status:, body:)` → 코드·상태 기반 오류 분류
- `ZAi::Error.new(message = nil, code: nil, http_status: nil)` — attr_reader `:code, :http_status`

## 오류 클래스 트리와 코드 매핑
- `ZAi::Error < StandardError` (공통)
  - `ConfigurationError` — 키 없음 (재시도 금지)
  - `AuthenticationError` — 1000, 1001, 1003 (재시도 금지)
  - `BalanceError` — 1113 (재시도 금지)
  - `SensitiveContentError` — 1301, finish_reason "sensitive" (재시도 금지)
  - `InvalidRequestError` — 1210..1215, 1261, finish_reason "model_context_window_exceeded" (재시도 금지)
  - `RateLimitError` — 1302, 1305, 1308 (재시도 1회 대상)
  - `TransientError` — 500, 1200, 1230, 1234, HTTP 5xx, 타임아웃·네트워크 6종 변환 (재시도 1회 대상)
  - `ResponseError` — finish_reason "length"·기타, content nil/빈값, 본문 파싱 실패, error 객체 없는 4xx

## 적용 Rule ID
- SEC-004: 키·요청 본문·응답 본문 미로그. 로그는 model/request_id/http_status/elapsed만. 오류 메시지에 본문 미포함
- SEC-005: 요청 본문에 `user_id`를 어떤 경우에도 넣지 않음(주석 명시)
- SEC-006: 공식 엔드포인트 ENDPOINT 상수, 외부 젬 없음
- GEN-010·GEN-012 기반: 클라이언트 자체 재시도 없음, 오류 분류로 재시도/비재시도 구분
- PRD 10.2: `reasoning_content` 폐기, `finish_reason == "stop"`만 성공, content JSON 파싱은 호출자 몫
- 오케스트레이터 지적 반영(2026-12-10): ① finish_reason 분기를 content 빈 값 검사보다 먼저 실행 — "sensitive"+빈 content가 SensitiveContentError로 정확히 분류됨 ② finish_reason `"network_error"` → TransientError(재시도 1회 대상, PRD 10.3·GEN-012)

## 자체 점검
- `ruby -c` 3파일: Syntax OK
- `bin/rubocop app/services/z_ai`: 3 files, no offenses
- 타임아웃 상수 OPEN_TIMEOUT=10 / READ_TIMEOUT=120, 상수 freeze

## 미해결 사항
- 실호출·테스트 미수행(계약상 금지) — Tester가 webmock 가짜 응답으로 검증 예정
- `retryable?` 같은 재시도 판단 헬퍼는 호출하는 Job(이후 태스크)에서 `case`로 분기하거나 필요 시 추가 요청
