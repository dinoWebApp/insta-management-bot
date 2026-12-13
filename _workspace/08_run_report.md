# Phase 8 — 실행 검증 기록 (브라우저 실측, RAILS_ENV=test 3100)

## 실측 결과(전부 통과)

| 항목 | 실측 |
|---|---|
| F-A 프레임 경로 분리(운영 장애) | 대시보드 프레임 src=`/dashboard_live`·콘텐츠 정상("봇 상태" 등) — SW 복원 대상("/")와 분리 확인 |
| F-A `/` 복원 | `last_path=/comment_inbox` 상태에서 referrer 없는 `/` 이동 → **댓글함 복원** |
| F-B 승인 대기 함 운영자 제외 | 운영자 대댓글 달린 댓글의 pending 2건 제외·정상 pending 1건만 표시(배지 "승인 대기 (1)") |
| F-D confirm(Drive off) | "승인하고 발송" 클릭 → confirm 실호출 기록("이 답글을 승인해 발송하시겠습니까?")·취소 시 제출 차단 |
| F-C 스크롤 복원 | 전체 목록 scrollY 600 → 행별 승인 제출(confirm 허용) → 리로드 후 **scrollY 600 복원**·sessionStorage 키 소모 확인 |

## 게이트(최종)

- 660 runs 2,953 assertions 0 failures 0 errors(직렬) · RuboCop 165 files 0 offenses · Brakeman Security Warnings 0
- 검증 서버 3100 종료·시드 복원 완료
- 검증 스크립트: tmp/make_pending.rb·tmp/make_visitor_comment.rb(Rails.env.test? 가드)

## 운영 확인 운영자 몫(IAB로 재현 불가)

- iOS Safari에서 대시보드 프레임이 정상 로드되는지(운영 장애 본 문제 — 프레임 경로 분리로 SW 충돌 제거)
- 홈 화면 앱 백그라운드→복귀 시 댓글함 유지
- 승인 클릭 시 confirm 표시(잠금 상태 등)
