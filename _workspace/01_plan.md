# 플랜 — CI 실패 수정 + 승인 대기 카드 정합

- 날짜: 2026-12-13 · 모드: 절약(lite) · 규모: **Standard** · 배치 이름: CI 안정성+승인 대기 정합
- 운영·CI 실측(a83a611 푸시 후 GitHub CI 실패 2건·대시보드 승인 대기 카드 3 vs 함 2):

| 문제 | 원인(확인 완료) | 수정 |
|---|---|---|
| CI: RegenerateReplyJobTest 실패 — `ZAi::ConfigurationError: Z.ai API 키가 설정되어 있지 않습니다` | 잡이 실제 `RegenerateReplyService.new(기본 ZAi::Client.new)`를 생성 — CI(RAILS_MASTER_KEY 주석·키 없음)에서 초기화 실패. WebMock은 HTTP만 가로채고 초기화 키 검증은 못 막음. 기존 Z.ai 테스트는 `Client.new(api_key: "test-key")` 주입 방식이라 문제 없었음 | test_helper에 **테스트 기본 더미 api_key** 전역 세팅(`Rails.application.credentials.config[:z_ai] = { api_key: "test-key" }` + `@options` 재구성 — memory 관용법). WebMock이 HTTP 가로채므로 초기화만 통과하면 됨. client_test의 credentials 임시 변경 테스트(197행)와 충돌 여부 확인 — original 저장/복원이면 무방 |
| CI: DashboardsControllerTest 간헐 — `create_comment!` RecordInvalid(uniqueness 검증) | `instagram_comment_id: "comment-#{next_number}"` — @sequence가 테스트 케이스마다 1부터 리셋되며 병렬·순서에 따라 DB 잔존 행과 충돌 | 식별자에 고유 접미사: `"comment-#{next_number}-#{SecureRandom.hex(4)}"`(media도 동일) — 유니크 충돌 원천 제거 |
| 승인 대기 카드 3 vs 함 2 | 승인 대기 함(`bot_pending_replies`)은 운영자 대댓글 있는 댓글 제외인데 지표 카드 `pending_now`는 전체 pending | `TodayMetricsQuery#pending_now`에 운영자 대댓글 제외 조건 추가 — 함·카드 수치 정합(RPL-001 — 운영자가 직접 답한 건은 조치 대기 아님) |

## 대상 파일·테스트

| 파일 | 변경 |
|:---|:---|
| `test/test_helper.rb` | 더미 api_key 전역 세팅 |
| `test/support/collection_test_data.rb` | 식별자 고유 접미사 |
| `app/queries/dashboards/today_metrics_query.rb` | pending_now 운영자 제외 |
| `test/queries/dashboards/today_metrics_query_test.rb` | 운영자 제외 테스트 |
| `test/controllers/comment_inboxes_controller_test.rb`(필요시) | 없으면 유지 |
| `PRD.md` 9.2 | 갱신(오케스트레이터 — 이미 함 기준 반영, 카드 문구 보완) |

- 완료 조건: **GitHub CI 재실행 녹색**(이 배치의 핵심 검증) + 로컬 전체 게이트

## 파이프라인·검증

- Standard: Phase 2(PRD) → Phase 3 Developer-lite → Phase 5 Reviewer-lite → 게이트(로컬) → **GitHub CI 재실행 확인**(오케스트레이터 — gh run watch) → Phase 9
- 리스크: 전역 credentials 세팅이 client_test의 "키 없으면 configured? false" 테스트와 충돌할 수 있음 — Developer가 해당 테스트 통과 확인
