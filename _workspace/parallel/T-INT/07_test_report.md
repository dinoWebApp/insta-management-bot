# T-INT 테스트 보고 — 화면·통합 테스트와 기존 테스트 보정 (Batch B 7-P)

날짜: 2026-12-11 · 검증 명령: `tmp/rt.sh bin/rails test test/controllers test/integration test/helpers test/jobs/verify_connection_job_test.rb` · `bin/rubocop` (같은 경로)

## 파일별 테스트 수

| 파일 | 상태 | 테스트 수 |
|---|---|---|
| `test/controllers/tone_learnings_controller_test.rb` | 신규 | 4 |
| `test/integration/tone_learning_flow_test.rb` | 신규 | 21 |
| `test/helpers/tone_learnings_helper_test.rb` | 신규 | 3 |
| `test/helpers/comment_collections_helper_test.rb` | 신규 | 3 |
| `test/jobs/verify_connection_job_test.rb` | 수정(3건 추가) | 8 (기존 5 + 신규 3) |

최종 실행 결과: **82 runs, 538 assertions, 0 failures, 0 errors, 0 skips** · RuboCop 9 files, no offenses.

## Rule ID 커버리지

| Rule ID / 근거 | 정상 | 경계 | 예외 |
|---|---|---|---|
| SEC-001 (비로그인 차단) | 로그인 없는 POST → 로그인 리다이렉트 + 잡 0건 | 관리자 없음 → 최초 설정 화면 | 잡 큐잉 0건 단언 |
| SEC-004 (토큰 비노출) | 연결 화면 전체 토큰 원문 0건, `••••0001`만 표시 | — | — |
| LRN-006 (수동 학습) | POST → LearnToneJob 정확히 1건 + 303 + notice | 연결 없어도 큐잉(잡이 멱등하게 건너뜀) | 비로그인 → 잡 0건 |
| LRN-006 (연결 직후 1회) | 검사 통과 → LearnToneJob 1건 | — | 검사 실패 → 0건 · 일시 오류 재시도 후 통과 → 그래도 1건(멱등) |
| LRN-004 (10쌍 미만 안내) | 9쌍 → 안내 문구 | 10쌍 → 안내 없음 | 0쌍 + 가이드 없음 → "봇을 켤 수 없습니다" |
| LRN-005 | 위 0쌍 케이스로 커버 | — | — |
| LRN-007 (참조 예시) | 접힌 목록에 댓글·답글 내용 표시 | — | 0쌍 → 목록 자체 없음 |
| 9.5 화면 구성 | 연결 있음 → 계정 정보 < 말투 학습 < 댓글 수집 순서 | — | 연결 없음 → 두 카드 없음 + 절차 안내 |
| DSH-003 (조치 시만 상자) | 실패 → 붉은 상자 + 사유 · 중단 → 다시 학습 안내 · 정지·지연 상자 | 정상·대기·완료·진행 중 → 상자 없음 | 중단 경계(10분 경과 → interrupted) |
| DSH-004 (빈 상태) | 학습 전 → "아직 학습하지 않았습니다…" | — | 수집 빈 상태 → "아직 수집하지 않았습니다…" |
| 13.1 (색채) | 헬퍼 테스트: 성공 green · 주의 amber · 오류 red · 중립 gray | — | 모르는 상태 → 글자 그대로 + 중립 |
| 13.2 (상태 표시) | 상태별 배지 글자 5종(학습)·4종(수집) | — | 알 수 없는 상태 |
| 12.5 / HTML 주입 방지 | 예시에 `<script>` → 이스케이프되어 문자열로 표시 | — | 실행되지 않음 단언(`assert_no_match`) |
| 8.3 · COL-004 (수집 정지) | 한도 정지 → 붉은 상자 + 복구 시각 + "(복구 예정)" | — | 연결 오류 정지 → "연결을 다시 확인해 주세요.", 복구 시각 없음 |
| COL-005 (지연) | 주기 3배 경과 → "수집이 늦어지고 있습니다." | — | — |
| 10.3 (검사 잡) | 기존 5건 유지 | — | 신규 3건은 LRN-006 멱등성 |

## 기존 테스트 변경 내역과 이유

- `test/jobs/verify_connection_job_test.rb`: **기존 5건은 한 줄도 고치지 않았다**(재시도 실패 경로 테스트는 여전히 유효 — 재시도 때도 타임아웃 스텁이 유지되어 실패로 마감된다). 검사 통과 시 `LearnToneJob` 큐잉이라는 새 동작(LRN-006)에 맞춰 테스트 3건을 추가했다: 통과 → 정확히 1건, 실패 → 0건, 일시 오류 재시도 후 통과 → 그래도 1건. `stub_instagram`으로 3단계를 모두 가짜 응답으로 처리(PRD 12.6 — 실호출 0건).

## 발견한 앱 결함

없음. 화면·컨트롤러·잡 모두 명세(9.5·8.3·13장·LRN-004/006)대로 동작했다.

## 커버하지 못한 항목

- 자동 새로고침의 실제 재요청 동작(브라우저 meta refresh)은 시스템 테스트 범위 — meta 태그 존재·부재만 단언했다.
- 수집 카드의 `next_run_at` 표시 값(마지막 시도 + 주기)은 상태 배지·상자와 함께 정확한 시각 문자열까지 단언하지 않았다(항목 행 존재만 확인).
- 말투 가이드가 있을 때 LRN-004 안내 문구 분기(`tone_guide_present`)는 가이드 입력이 4단계 기능이라 예시 0쌍 + 가이드 없음 케이스만 검증했다.
- 학습 카드의 '지금 확인' 직후 리다이렉트 새로고침은 기존 `instagram_connections_controller_test.rb`가 커버(중복 제외).
