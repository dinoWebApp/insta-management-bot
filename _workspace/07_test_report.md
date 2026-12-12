# 07_test_report.md — Batch D(4단계: F7 대시보드 + F8 댓글함 + F9 설정) 테스트 결과 (2026-12-12, Phase 6-4 뒤 최종)

## 전체 게이트(7-S — 직렬 최종)

| 항목 | 결과 |
|:---|:---|
| `bin/rails test` | **613 runs · 2,672 assertions · 0 failures · 0 errors · 0 skips**(3단계 종료 시점 515 runs·2,216 assertions → +92개) |
| `bin/rubocop` | 159 files inspected, no offenses |
| `bin/rails zeitwerk:check` | All is good! |
| `bin/brakeman` | No warnings found(1차 게이트의 SQL 보간 Weak 경고 1건 → 인라인화로 소멸) |

영역별(합계 613): controllers(대시보드 13 · 댓글함 24 · 설정 15 추가) · queries(dashboards 17 · comment_inboxes 13 추가) · services(bot_settings 11 추가) · models(bot_setting +1) — 신규 화면·쿼리·서비스 테스트 +92, 기존 515 유지.

## 병렬 테스트 3분할 (7-P — tester-lite 3명, 실행은 `tmp/rt.sh` 직렬)

| 태스크 | 파일 | 규모 | 비고 |
|:---|:---|:---|:---|
| T-DASH 대시보드 | `test/controllers/dashboards_controller_test.rb`(10), `test/queries/dashboards/*`(17) | 27 tests · 81 assertions | DSH-001 경계(23:59/00:01)·지표 5종·경고 6종·DSH-004 안내 3단계·SEC-001·60초 갱신. 코드 버그 없음 |
| T-INBOX 댓글함 | `test/controllers/comment_inboxes_controller_test.rb`(24), `test/queries/comment_inboxes/*`(13) | 37 runs · 114 assertions | **앱 결함 1건 발견**(flash_after 키워드 인자 불일치 — 5액션 500) → Phase 6 수정. 상태 탭 7종 매핑·기간 경계·페이지네이션·행 작업 7종·RPL-011 |
| T-SET 설정 | `test/controllers/bot_settings_controller_test.rb`(15), `test/services/bot_settings/*`(11), `test/models/bot_setting_test.rb`(+1) | 45 runs · 210 assertions | RPL-014 3조건(정상·경계·복수 이유)·check_reasons 상태 미변경·Disable 보존·permit에서 enabled 제외·내비 4항목·root |

## 테스트가 찾은 코드 결함 → Phase 6 수정

| 결함 | 발견 | 수정 |
|:---|:---|:---|
| `comment_inboxes_controller` — `flash_after` 키워드 인자 불일치 → **5개 행 작업 액션이 서비스 실행 뒤 500**(approve·revise·reject·manual·delete_posted) | T-INBOX (10 errors) | 호출부 5곳을 `success_message:` 키워드로 통일 — 37 runs 150 assertions 0 failures |
| 7-S 게이트 — `inbox_query.rb` 상수 SQL 문자열 보간 → Brakeman SQL Injection(Weak) 경고 | 7-S 게이트 | `NOT EXISTS` heredoc 인라인화(의미 동일) — Brakeman 0 소멸, T-INBOX 회귀 없음 |
| `dashboards_controller_test` — SEC-003 rate_limit 카운터가 테스트 간 누적(travel_to 고정으로 3분 창 미만료 → 12번째 로그인 429) | 재리뷰 확인 라운드 | `test_helper` IntegrationTest setup에 `Rails.cache.clear` + dashboards 파일 setup에 super 누락 수정 — 단독 2회·전체 613 runs 0 failures |

## Rule ID 커버리지

| Rule ID | 범위 | 테스트 |
|:---|:---|:---|
| DSH-001 | 오늘 집계 한국 시간 경계(23:59/00:01) | T-DASH |
| DSH-002 | 지표 카드 → 댓글함 필터 링크 5종(status·period) | T-DASH |
| DSH-003 | 경고 영역 조치 필요 항목만(정상 시 빈 배열) | T-DASH |
| DSH-004 | 처음 사용 안내 3단계(연결 없음·학습 전·봇 꺼짐) | T-DASH |
| RPL-001 | 승인 모드 미승인 미발송(승인 액션 → Approve+큐잉) | T-INBOX |
| RPL-002 | 자동 모드 가드 통과 즉시 발송(3단계 테스트 유지) | 기존 |
| RPL-003 | 모드 전환 소급 없음(행 mode 기록) | T-SET·T-DASH |
| RPL-006 | 시간당 상한 경계 | T-INBOX |
| RPL-009~010 | 실패 재시도·계정 제한(3단계 테스트 유지) | 기존 |
| RPL-011~013 | 거절 사유 4종·수정 이력·직접 작성·삭제 | T-INBOX |
| RPL-014·LRN-005 | 봇 켜기 3조건 검증·이유 표시·버튼 비활성 | T-SET |
| LRN-003 | 말투 가이드 2,000자 입력(생성 시 프로필 앞 적용은 3단계 테스트 유지) | T-SET |
| SEC-001 | 신규 화면 전부 로그인 필요 | T-DASH·T-INBOX·T-SET |
| 12.5 | 상태 색+텍스트 병기(건너뜀/보류/실패 사유 표시) | T-INBOX |

## 커버하지 못한 것

- 승인 후 실제 발송까지의 화면 전이(posted 전환은 발송 잡 몫 — 잡 체인은 3단계 테스트로 검증)
- 브라우저 시스템 테스트(turbo_confirm 실제 클릭), 모바일 반응형, 운영 배포 뒤 주기 작업
- `instagram_reply_test` revise_text! 이력 타임스탬프 1ms 경합(Batch C 유산 — 재리뷰 M6, 다음 배치)
- 대시보드 60초 자동 갱신의 실제 재요청(meta 태그 존재만 검증)
