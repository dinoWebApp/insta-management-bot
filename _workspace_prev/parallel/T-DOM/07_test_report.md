# T-DOM 테스트 보고서 (도메인 모델·서비스·잡)

날짜: 2026-12-10 · Tester(절약 모드)

## 1. 작성 파일과 테스트 수

| 파일 | 테스트 수 |
|:---|:---|
| `test/support/connection_test_data.rb` | (공용 데이터 헬퍼 — 브리핑 지정 코드 그대로) |
| `test/models/operator_test.rb` | 8 |
| `test/models/instagram_connection_test.rb` | 14 |
| `test/models/instagram_connection_check_test.rb` | 10 |
| `test/models/bot_setting_test.rb` | 12 |
| `test/services/instagram_connections/verify_service_test.rb` | 10 |
| `test/services/instagram_connections/connect_service_test.rb` | 3 |
| `test/services/instagram_connections/disconnect_service_test.rb` | 1 |
| `test/services/instagram_connections/refresh_token_service_test.rb` | 6 |
| `test/jobs/verify_connection_job_test.rb` | 5 |
| `test/jobs/refresh_instagram_token_job_test.rb` | 2 |

합계 71 테스트 (파일 실행 시 클래스당 73 런 집계).

## 2. 최종 실행 결과

```
tmp/rt.sh bin/rails test test/models test/services/instagram_connections test/jobs
# Running:
.........................................................................
Finished in 0.413183s, 176.6772 runs/s, 670.4051 assertions/s.
73 runs, 277 assertions, 0 failures, 0 errors, 0 skips

bin/rubocop test/support/connection_test_data.rb test/models test/services test/jobs
15 files inspected, no offenses detected
```

외부 API 실호출 0건 — 전부 WebMock 스텁 또는 `FakeInstagramClient` 주입으로 대체했다. 모든 테스트에 Rule ID 주석을 달았고 `travel_to`/`travel`로 시각을 고정했다. 각 테스트 클래스에 `WebMock.reset!` teardown을 두었다.

## 3. 커버한 Rule ID

SEC-002, SEC-004, ACC-001, ACC-002, ACC-003, ACC-004(만료 경고·갱신 결과 기록 경로), ACC-005, ACC-007, F2(검사 3단계·결과 5종), F9(설정 기본값·범위·차단 목록), 8.2(computed_status 우선순위·경계), 10.1.1(오류 분류·호출 한도 usage), 10.3(동시 검사 방지·stale 마감·재시도 상한·멱등성·해제 경합), 11.1(기본값·범위·1행 제약).

## 4. 구현 결함

앱 코드를 수정하지 않는 규칙에 따라 확인한 잠재 이슈 — 최종적으로는 모두 테스트가 통과하므로 **남아 있는 실패 테스트는 0건**이다. 참고 관찰 2건:

1. **두 번째 연결·설정 생성은 `RecordNotUnique`가 아니라 모델 검증(`RecordInvalid`)으로 막힌다.** `InstagramConnection`·`BotSetting`이 `singleton_key`에 모델 수준 uniqueness 검증을 두고 있어 DB 유니크 제약까지 도달하지 않는다. 저장 거부라는 요구사항 자체는 충족되므로 결함으로 보지 않았고, DB 제약 경로는 `save!(validate: false)`로 직접 검증했다(SEC-002 운영자는 모델 검증이 없어 브리핑대로 `RecordNotUnique` 확인).
2. **검사 기록이 외부에서 삭제된 뒤 `VerifyService`가 실행되면 `check.reload`의 `RecordNotFound`(서비스 주석의 의도)보다 먼저 `pass_step!`의 `update!`가 진행된다.** 다른 프로세스에서 지워진 경우 UPDATE 0행은 오류 없이 지나가므로 최종적으로는 의도대로 `RecordNotFound`로 끝난다(테스트에서 SQL delete로 재현해 확인). 같은 메모리 객체를 `destroy!`하면 frozen 오류가 먼저 나지만 이는 테스트 재현 방식의 문제로 실제 경합 시나리오와 다르다. 개선 여지: `pass_step!`/`fail!`이 0행 갱신을 감지하면 명시적으로 `RecordNotFound`를 내면 의도가 코드로 드러난다.

## 5. 주의 사항

- 테스트 DB가 SQLite 단일 파일이라 모든 실행을 `tmp/rt.sh` 직렬화 래퍼로 수행했다.
- 같은 테스트 안에서 연결 행을 2개 이상 만들 때는 `singleton_key`·`instagram_account_id` 유니크 검증을 피하기 위해 고유 값을 지정하는 `create_other_connection!` 헬퍼를 파일 내에 두었다.
- `update`가 실패한 뒤에는 메모리에 실패한 값이 남아 후속 갱신에 영향을 주므로 경계 검증 테스트에서 `setting.reload` 후 진행한다(테스트 작성 시 흔한 함정 — 앱 결함 아님).
- 브리핑의 `update?`라는 이름의 메서드는 Rails에 없어 표준 `update`를 사용했다.
