# T-C 테스트 보고 — 외부 API 클라이언트 (Instagram·Z.ai)

## 1. 작성 파일과 테스트 수

| 파일 | 테스트 수 |
|:---|:---|
| `test/services/instagram/client_test.rb` | 18 |
| `test/services/instagram/error_classification_test.rb` | 11 |
| `test/services/z_ai/client_test.rb` | 17 |
| `test/services/z_ai/error_classification_test.rb` | 11 |
| **합계** | **57 (158 assertions)** |

## 2. 최종 실행 결과

```
tmp/rt.sh bin/rails test test/services/instagram/client_test.rb test/services/instagram/error_classification_test.rb test/services/z_ai/client_test.rb test/services/z_ai/error_classification_test.rb

Finished in 0.421356s, 135.2775 runs/s, 374.9798 assertions/s.
57 runs, 158 assertions, 0 failures, 0 errors, 0 skips

bin/rubocop (동일 4파일)
4 files inspected, no offenses detected
```

## 3. 커버한 Rule ID

- SEC-004(토큰·키·본문 로그/예외 메시지 비노출), SEC-005(user_id 미포함), SEC-006(공식 엔드포인트·요청 형식)
- ACC-003(refresh_access_token, 버전 경로 없음), ACC-005(190 → InvalidTokenError 분류 기반)
- COL-004(RateLimitError + regain_access_in 보강), COL-006(limit=50)
- 10.1.1 Instagram 오류 분류 표 전부(190·102 / 3·10·200·250·299 / 4·17·32·613·80002 / 368 / 1·2 / is_transient / 미분류), 속성 보존, 문자열 코드 정규화
- 10.2 Z.ai 오류 분류 표 전부(1000·1001·1003 / 1113 / 1301 / 1210~1215·1261 / 1302·1305·1308 / 500·1200·1230·1234 / 기타), 정수 코드, error 객체 없음(5xx/4xx), finish_reason 분기 6종, content 빈 문자열
- 10.3(클라이언트 자체 재시도 없음 — 5xx·타임아웃에서 HTTP 요청 정확히 1회, 네트워크 오류 → TransientError, 비-JSON 2xx → TransientError)

## 4. 구현 결함

없음. 모든 테스트가 앱 코드 수정 없이 통과했다. 앱 동작은 브리핑의 시나리오 기대와 일치했다.

## 5. 주의 사항

- WebMock 4의 `req.uri`는 `Addressable::URI` — `include?` 단언에는 `req.uri.to_s`가 필요했다(테스트 작성 실수로 처음에 5건 에러, 테스트만 수정).
- Z.ai `Error.from_response`는 `code`를 응답 원본형(문자열/정수) 그대로 보존한다 — 분류는 `to_s`로 정규화되어 정수 코드도 동일하게 분류됨을 확인했다.
- `ZAi::Client#configured?` 검증은 `ENV["ZAI_API_KEY"]`를 nil로 바꿨다가 ensure에서 원복한다.
- 외부 API 실호출 0건(전부 WebMock 스텁), `bin/rails runner` 등 미사용. 로그 캡처 테스트에서 토큰/키/본문 값을 어설션에만 사용하고 출력하지 않았다.
