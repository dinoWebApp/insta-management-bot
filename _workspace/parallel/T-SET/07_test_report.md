# 07_test_report.md — Batch D 7-P T-SET 봇 설정 테스트

## 결과 요약
- 실행: `RAILS_ENV=test tmp/rt.sh bin/rails test test/controllers/bot_settings_controller_test.rb test/services/bot_settings test/models/bot_setting_test.rb`
- **45 runs, 210 assertions, 0 failures, 0 errors, 0 skips**
- RuboCop: 대상 4파일 — no offenses
- 외부 API 실호출 0건(스텁·credentials 재구성만 사용, WebMock 전역 차단)

## 테스트 목록

### test/services/bot_settings/enable_service_test.rb (신규, 9개)
| 테스트 | Rule ID |
|---|---|
| 3조건 충족 → 켜기 + auto_stopped_at 해제 | RPL-014·RPL-010 |
| 연결 없음 → 실패 + 연결 이유 | RPL-014 조건① |
| 연결 오류(last_error_code) → 실패 | RPL-014 조건①·ACC-005 |
| AI 키 미등록 → 실패 + 키 이유 | RPL-014 조건② |
| 예시·가이드 모두 없음 → 실패 + 학습 이유 | RPL-014 조건③·LRN-005 |
| 말투 가이드만 있어도 충족(경계) | LRN-005 |
| 학습 예시만 있어도 충족(경계) | LRN-005 |
| 복수 미충족 → 이유 3개 배열 | RPL-014 |
| check_reasons는 상태 미변경 | 9.4 |

### test/services/bot_settings/disable_service_test.rb (신규, 2개)
| 테스트 | Rule ID |
|---|---|
| enabled=false + auto_stopped_at 보존 | RPL-010 |
| 이미 꺼져 있어도 멱등 | — |

### test/models/bot_setting_test.rb (기존 파일에 추가만, +1개)
| 테스트 | Rule ID |
|---|---|
| stop! → auto_stopped_at 기록 | RPL-010·11.1 |

### test/controllers/bot_settings_controller_test.rb (신규, 15개)
| 테스트 | Rule ID |
|---|---|
| show 비로그인 → 302 | SEC-001 |
| show 로그인 → 200 | SEC-001·9.4 |
| 조건 미충족 → 켜기 버튼 disabled + 이유 목록 표시 | 9.4·RPL-014 |
| 설정 폼 요소 존재(모드 라디오·숫자 입력·가이드/차단 textarea·AI 모델 라디오) | 9.4 |
| update 유효 값 저장 + 303 + 플래시(permit 10항목 전부 + 차단 목록 정규화) | F9 |
| 수집 주기 0 → 422 재렌더 | F9 |
| 최대 길이 1001 → 422 | F9·GEN-007 |
| 가이드 2001자 → 422 | F9 |
| permit 외 파라미터 무시 — enabled는 update로 변경 불가 | RPL-001·014 |
| enable 비로그인 → 302 | SEC-001 |
| disable 비로그인 → 302 | SEC-001 |
| enable 조건 충족 → 켜짐 + auto_stopped_at 해제 | RPL-014·RPL-010 |
| enable 미충족 → 꺼짐 유지 + 이유 alert | RPL-014 |
| disable → 꺼짐 + auto_stopped_at 보존 | RPL-010 |
| root → 200 + 헤더 내비 4항목 | 9.0 IA |

## 구현 노트
- `ZAi::Client.configured?`는 credentials 기반이라 ENV 조작 대신 기존 패턴(`test/services/z_ai/client_test.rb`)과 동일하게 `credentials.config[:z_ai]` 임시 교체 + `@options` 재구성 헬퍼를 각 테스트 파일 안에 둠(공유 스텁 파일 수정 없음).
- 학습 예시 생성은 공유 `CollectionTestData.create_example_pair!`, 연결은 `ConnectionTestData.create_connection!` 재사용.
- 기존 bot_setting_test.rb는 수정 없이 stop! 기록 테스트만 추가(기존 stop!·enabled 단언과 공존 확인).

## 주의 사항
- 테스트 DB FK 잔여 행 오류 없음 — 정리 명령 불필요했음.
- 뷰 disabled 버튼 단언은 정규식(`/<button[^>]*disabled[^>]*>켜기<\/button>/`)으로 함(button_to가 아닌 disabled button 마크업 의존).
