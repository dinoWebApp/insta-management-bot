# T-INT 테스트 보고서 (컨트롤러·통합 흐름)

날짜: 2026-12-10 · 환경: Rails 8.1.4.1 / Ruby 4.0.10 / minitest 6.1.0 / WebMock 4

## 1. 작성 파일과 테스트 수

| 파일 | 테스트 수 |
|:---|:---|
| `test/controllers/sessions_controller_test.rb` | 10 |
| `test/controllers/setups_controller_test.rb` | 6 |
| `test/controllers/instagram_connections_controller_test.rb` | 15 |
| `test/integration/login_required_test.rb` | 4 |

합계 35개 (241 assertions).

## 2. 최종 실행 결과

```
tmp/rt.sh bin/rails test test/controllers/sessions_controller_test.rb test/controllers/setups_controller_test.rb test/controllers/instagram_connections_controller_test.rb test/integration/login_required_test.rb
35 runs, 241 assertions, 0 failures, 0 errors, 0 skips

bin/rubocop (같은 4개 파일)
4 files inspected, no offenses detected
```

## 3. 커버한 Rule ID

- SEC-001 (로그인 필수·로그아웃·블랭크 토큰), SEC-002 (최초 1회 관리자 생성 + 유니크 제약 경합), SEC-003 (시도 제한 10회→429·ID 정규화 집계), SEC-004 (비밀번호·토큰 평문 비노출)
- ACC-002 (검사 잡 enqueue, 통과 전 연결 미저장), ACC-003 (24시간 갱신 제한 안내·갱신 잡), ACC-004 (갱신 실패 안내), ACC-005 (해제 시 봄 정지·이력 삭제)
- 8.2 (지금 판정 상태: 정상·만료 임박·오류·갱신 실패 배지), 10.3 (끊긴 running 검사 10분 초과 시 failed 마감)
- F1·F2 화면 요구사항(연결 절차 5단계 문구, 비밀번호형 토큰 입력란, 자동 새로고침 메타태그 등)

## 4. 구현 결함

없음 — 앱 코드를 고치지 않고도 모든 시나리오가 통과했다.

## 5. 주의 사항

- **테스트 작성 과정에서 발견·해결한 것** (앱 결함 아님):
  - `Operator.delete_all`이 픽스처 운영자까지 지우므로, '운영자 있음' 시나리오는 테스트 안에서 운영자를 다시 만드는 `ensure_admin!` 헬퍼를 쓴다.
  - SEC-003 시도 제한이 메모리 캐시에 누적되므로(`log_in_as`도 `create` 액션을 거침) 4개 파일 모두 setup/teardown에서 `Rails.cache.clear`를 한다. 새 통합 테스트 파일도 이 패턴을 따라야 한다.
  - minitest 6.1에서는 `minitest/mock`(Object#stub)이 코어에서 분리되어 없다. SEC-002 경합 테스트는 `singleton_class.alias_method`로 `Operator.exists?`를 잠깐 교체하는 방식을 쓴다.
  - `InstagramConnectionCheck.only_one`은 이 Rails 버전에 없다 — `order(:id).last`로 대체했다.
  - 연결 검사 기록의 "access_token: nil" 재현은 `validates :access_token, presence: true, on: :create` 때문에 생성 인자로 줄 수 없어, 저장 뒤 `update_column`으로 비운다.
- `test/support/connection_test_data.rb`(다른 태스크 소유)가 전역 `create_connection!`·`FAKE_TOKEN`을 제공하며, 컨트롤러 테스트가 이를 사용한다. `create_check!`만 소유 파일 안에 private 헬퍼로 뒀다.
- 외부 API 실호출 0건 — 연결 POST는 잡 enqueue까지만 검증(`assert_enqueued_with`), `perform_enqueued_jobs` 미사용. 토큰은 가짜 값만 사용했다.
- POST `/instagram_connection/refresh` 성공 리다이렉트는 `instagram_connection_path(refreshing: "1")`이다(자동 새로고침 1회용 파라미터).
