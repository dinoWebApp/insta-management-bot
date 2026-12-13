# 03_implementation — 대시보드 지표 '조치 대기' 기준 적용 (Standard Phase 3, 2026-12-13)

## 변경 요약
- `app/queries/dashboards/today_metrics_query.rb` — `SUPERSEDED_BY_NEWER_REPLY` 상수(같은 댓글에 id가 크고 status가 posted·pending인 답글 존재 시 제외, 파라미터 없는 문자열 상수) 추가. `hold_now`·`failed_today`에 `.where.not(SUPERSEDED_BY_NEWER_REPLY)` 적용 — 해결된 이력 행(RPL-011 교체 이력)을 지표에서 제외(9.2 조치 대기 기준)
- `app/queries/dashboards/warnings_query.rb` — failed_today 카운트에 동일 상수 적용(`Dashboards::TodayMetricsQuery::SUPERSEDED_BY_NEWER_REPLY` 참조, 단일 정의). 실패 누적 경고도 조치 대기 기준으로 산정
- `test/queries/dashboards/today_metrics_query_test.rb` — 테스트 5건 추가: 실패+이후 posted 제외, 실패+이후 없음 포함, hold+이후 pending 제외, hold+이후 없음 포함, 이후 답글이 failed면 제외하지 않음(경계)
- `test/queries/dashboards/warnings_query_test.rb` — 테스트 1건 추가: 실패 6건 중 5건이 이후 posted로 해결 → 경고 미표시(조치 대기 1건 < 임계 5)
- 뷰·컨트롤러·PRD 무변경(쿼리 결과만 변경)

## 적용 Rule ID
9.2(PRD — 지표 조치 대기 기준)·DSH-003·RPL-011(이력 보존 — 행 삭제 없이 집계만 제외)

## 검증 결과
- bin/rubocop (대상 4파일): no offenses
- bin/rails test test/queries/dashboards: 23 runs, 41 assertions, 0 failures, 0 errors
- bin/brakeman: No warnings found
