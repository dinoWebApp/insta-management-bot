# 05_review — ZAI-EFFORT (reasoning_effort 파라미터 추가, 기본 low)

**판정: APPROVED** (2026-12-12, reviewer-lite — 읽기 전용 검토)

지적: BLOCKER 0 · MAJOR 0 · MINOR 0 · SUGGEST 2

## 판정 근거 (브리핑 기준 5항목)

1. **계약 정합 — 통과.** PRD 10.2(v0.7) 문구("봇 호출은 기본 low를 보낸다", low·high·max, GLM-5.2+, 미전송 시 API 기본 max, 3단계 답글 생성은 품질 보고 판단)·코드(`chat_json(reasoning_effort: "low")` 기본값, 본문 최상위 항상 전송, override 가능)·테스트(기본 low + "high" override)가 같은 계약을 말한다. 1-hop 확인: `app/services/tone_learnings/generate_profile_service.rb:37-42`의 `chat_json` 호출은 `reasoning_effort`를 넘기지 않아 기본 low를 받는다(무변경 확인). `test/support/collection_test_data.rb:166`의 `FakeZAiClient#chat_json`은 `**_options`로 새 키워드를 흡수해 학습 테스트가 깨지지 않는다.
2. **SEC-004·SEC-005 회귀 없음 — 통과.** `log_safe`는 model·request_id·http_status·elapsed만 남기고(본문·키 비노출 유지), 본문 추가 키는 고정 enum 문자열이라 방문자 데이터가 없다. `user_id` 부재 테스트(SEC-005)와 `request_id`·`temperature` 조건부 키 동작 테스트가 변경 없이 통과한다. SEC-004 로그 비노출 테스트도 그대로 통과.
3. **오류 경로 — 통과.** 변경은 `build_body` 구성뿐이고 `post`·`handle_response`는 무변경 — sensitive·length·network_error·model_context_window_exceeded·미지정 finish_reason·401·5xx·타임아웃 분류와 "재시도 없음" 단언이 전부 유지된다(테스트 20건 전부 통과로 확인).
4. **테스트 품질 — 통과.** 신규 2건 모두 WebMock이 잡은 실제 요청 본문을 `JSON.parse`해 `"reasoning_effort"` 값을 단언한다(형식적 통과 아님). Rule ID(10.2) 주석 유지, 기존 `assert_requested_once_with` 헬퍼 재사용으로 스타일 일관.
5. **문서 — 통과.** PRD 10.2 문구가 실제 동작(항상 low 전송 — "미전송 시 기본 max"는 API 측 동작 설명으로 정확히 구분되어 있음)과 일치한다. 문서 정보 v0.7·수정일 갱신도 정확.

## 지적 목록

### SUGGEST 1 — `reasoning_effort` nil 가드 부재(일관성)
- 위치: `app/services/z_ai/client.rb:57-68`
- 근거: `request_id`·`temperature`는 `unless request_id.nil?`로 nil이면 키를 생략하지만, `reasoning_effort`는 호출자가 명시적으로 `nil`을 넘기면 `"reasoning_effort" => nil`이 그대로 본문에 실린다(PRD 10.2 기준 미전송 시 API 기본 max가 적용되는 상황과 어긋날 수 있다).
- 현실 영향: 현재 호출부는 GenerateProfileService 하나뿐이고 nil을 넘기지 않아 런타임 영향 없음. 3단계에서 답글 생성 호출부가 생길 때 실수 여지가 있는 정도.
- 제안: `body["reasoning_effort"] = reasoning_effort unless reasoning_effort.nil?` 패턴으로 다른 옵션 키와 통일하거나, 3단계 착수 시 호출부 계약에 "문자열만 넘긴다"를 명시.

### SUGGEST 2 — 배치 범위 밖 문서 변경이 같은 작업 트리에 섞여 있음(커밋 분리 참고)
- 위치: `PRD.md` 14장 #8~#11(2026-12-12 실계정 수집 확인 기록 갱신)
- 근거: 브리핑이 이번 배치의 PRD 범위로 명시한 것은 10.2 사고 항목 + 문서 정보 v0.7뿐이다. 14장 갱신은 AGENTS.md·progress.json의 선행 변경(실계정 확인 기록)과 같은 성격으로 보이나, v0.7 수정일 이력 행에는 14장 갱신 항목이 별도로 없다.
- 제안: 커밋을 나눈다면 문서 이력 행에 14장 갱신을 포함하거나 선행 변경 커밋에 귀속. 코드 판정에는 영향 없음.

## 검증한 것
- `git diff --no-textconv` 전체(5파일) + 미추적 `_workspace/parallel/ZAI-EFFORT/03_implementation.md` 대조
- `app/services/z_ai/client.rb` 전문, `test/services/z_ai/client_test.rb` 전문(기존 18건 의미 보존 확인)
- 1-hop: `tone_learnings/generate_profile_service.rb` 호출부, `test/support/collection_test_data.rb` FakeZAiClient
- `RAILS_ENV=test tmp/rt.sh bin/rails test test/services/z_ai/client_test.rb` → **20 runs, 40 assertions, 0 failures, 0 errors, 0 skips**

## 검증하지 않은 것
- 전체 게이트(381 runs·rubocop 0·brakeman 0·zeitwerk) — 오케스트레이터 통과 보고에 근거
- 실호출 스모크(reasoning_effort 수용, 사고 토큰 1개) — 외부 API 실호출 금지(PRD 12.6)에 따라 오케스트레이터 보고에 근거
- `AGENTS.md`·`.zcode/progress.json` 상세 검토 — 브리핑 기준 "선행 변경·참고만"이므로 스캔만 수행

---

## 오케스트레이터 수정분 (2026-12-12)

- SUGGEST 1 → 반영: `build_body`에서 reasoning_effort를 nil 가드 조건부 키로 변경(request_id·temperature와 같은 스타일 — 명시적 nil은 키 자체를 보내지 않는다). 테스트 추가: "reasoning_effort에 nil을 넘기면 키 자체가 없다 (10.2)".
- SUGGEST 2 → 커밋 때 반영: PRD 14장 #8~#11 갱신(실계정 확인)과 이번 배치 변경의 귀속을 커밋 분리·메시지로 구분한다.
- 수정 뒤 검증: client_test 재실행·전체 테스트·rubocop 통과(아래 오케스트레이터 게이트 기록).
