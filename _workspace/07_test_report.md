# 테스트 기록 — 답방 도우미(목록만)(2026-12-28)

## 스코프

- 구현 후: 49 runs / 196 assertions / 0 failures(모델 6·쿼리 11·컨트롤러 10·대시보드 2)
- 리뷰 WARNING 반영 후: **51 runs / 201 assertions / 0 failures**(빈 username 제외·삭제분 제외 케이스 2건 추가)
- `RAILS_ENV=test tmp/rt.sh` 단일 프로세스 · zeitwerk OK · RuboCop 0

## 게이트(오케스트레이터 · WARNING 반영 코드 기준)

| 항목 | 결과 |
|:---|:---|
| 전체 테스트 | **741 runs, 3,178 assertions, 0 failures, 0 errors, 0 skips** |
| `bin/rubocop` | 177 files inspected, no offenses |
| `bin/brakeman` | No warnings found |
| `bin/rails zeitwerk:check` | All is good |

## 커버리지 요약(신규)

- 판정 로직(시계 고정 travel_to): 대기/완료 판정·**완료 시각 == 마지막 댓글 시각 경계(완료 유지)**·**새 댓글 → 자동 재대기**·30일 경계(29일 포함·31일 제외)·정렬(pending 먼저 최신순)·pending_count
- 제외 조건: 운영자(owner) 댓글·빈 username("")·삭제 댓글(deleted_on_instagram — 삭제분이 유일하면 계정 제외)
- 모델: mark_done! 신규/갱신(멱등)·유니크·remove! 미존재 조용히
- 컨트롤러: SEC-001 비로그인 차단(GET/POST)·index 200·create upsert·undo·username 빈 값/공백/@접두사 정규화·303
- 대시보드: 답방 대기 카드 표시(N명)·0명 미표시

## 운영 확인 항목(배포 뒤)

- 사이드바 "답방" 화면 — 대기 목록·프로필 링크(새 탭/앱 전환)·답방 완료→완료 섹션 이동
- 완료 표시 후 그 계정이 새 댓글 → 대기로 자동 복귀
- 대시보드 "답방 대기 N명" 카드·클릭 이동
- 실데이터에서 빈 아이디·삭제 댓글 행이 안 보이는지
