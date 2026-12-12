# T-DASH 테스트 보고서 (Batch D 7-P, 2026-12-12)

## 결과 요약

- **27 tests, 81 assertions, 0 failures, 0 errors, 0 skips** — 통과
- `bin/rubocop` 생성 파일 3개 — **no offenses**
- 실행: `RAILS_ENV=test tmp/rt.sh bin/rails test test/controllers/dashboards_controller_test.rb test/queries/dashboards`
- 외부 API 실호출 0건(외부 클라이언트를 부르지 않는 화면·쿼리 — WebMock 전역 활성 유지)

## 파일 (화이트리스트 3개)

- `test/controllers/dashboards_controller_test.rb` (10 tests)
- `test/queries/dashboards/today_metrics_query_test.rb` (6 tests)
- `test/queries/dashboards/warnings_query_test.rb` (11 tests)

## 테스트 목록

### TodayMetricsQueryTest
| 테스트 | Rule ID |
|---|---|
| 새 댓글 오늘 created_at 기준 — 어제 23:59 제외·오늘 00:01 포함(경계) | DSH-001 |
| 새 댓글 대댓글 포함 집계 | 9.2 |
| 발송 완료 — 오늘 posted_at + posted만 | DSH-001 |
| 승인 대기·보류는 현재 상태 건수 | 9.2 |
| 실패 — 오늘 updated_at(실패 마감 대체)만 | 11.3 |
| 빈 데이터 → 5종 모두 0 | 9.2 |

### WarningsQueryTest
| 테스트 | Rule ID |
|---|---|
| 정상 상태 → 빈 배열 | DSH-003 |
| 연결 오류 → connection_error | ACC-005 |
| 연결 확인 실패 → check_failed | ACC-003 |
| auto_stopped_at 있음 → auto_stopped | RPL-010 |
| auto_stopped_at 없는 수동 끄기 → 경고 없음(경계) | RPL-010 |
| 수집 정지 → collection_paused | COL-004 |
| 복구 시각 경과 → 경고 없음(경계) | COL-004 |
| AI 키 미등록 → ai_key_missing | RPL-014 |
| 오늘 실패 5건 → failed_accumulated | DSH-003 |
| 오늘 실패 4건 → 경고 없음(임계값 경계) | DSH-003 |
| 어제 실패 5건 → 경고 없음 | DSH-001 |

### DashboardsControllerTest
| 테스트 | Rule ID |
|---|---|
| 비로그인 GET / → 로그인 리다이렉트 | SEC-001 |
| 로그인 → 200 + 60초 자동 갱신 meta | 9.2 |
| 지표 카드 5개 링크가 댓글함 필터(status·period)로 이동 | DSH-002 |
| 연결 없음 → 안내 1단계 | DSH-004 |
| 연결됨·학습 전 → 안내 2단계(1·3단계 비노출) | DSH-004 |
| 학습 완료·봇 꺼짐 → 안내 3단계(1·2단계 비노출) | DSH-004 |
| 3조건 충족 → 안내 숨김 | DSH-004 |
| 오늘 댓글 11건 → 최신 10건만·최신순·어제 댓글 제외 | 9.2·DSH-001 |
| 오늘 답글 11건 → 최신 10건만 | 9.2 |
| 오늘 댓글 없음 → 빈 상태 문구 | 9.2 |

## 구현 시 유의 사항

- AI 키 경고는 `Rails.application.credentials.config[:z_ai]` 교체 방식으로 조작(learn_tone_job_test.rb 관례) — setup에서 키를 넣어 ai_key_missing이 섞이지 않게 함
- WarningsQuery는 봇 정지 등 아무 상태도 만들지 않는 읽기 전용 쿼리라 가짜 클라이언트 불필요 — 데이터 심기만으로 검증
- 실패 원인 분류 기록: 초기 4건 오류는 전부 테스트 오류(`create_comment!`에 게시글 미전달 → `instagram_post_id` nil RecordInvalid). 코드 버그 0건
