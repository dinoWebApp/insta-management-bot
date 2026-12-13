# 플랜 — 대시보드 실패·보류 지표를 "조치 대기" 기준으로 개선

- 날짜: 2026-12-13 · 모드: 절약(lite) · 규모: **Standard** · 배치 이름: 지표 조치 대기 기준
- 운영 실측(d1784c4~9308f56): 실패·보류 답글을 다시 생성·재시도로 발송 완료했는데 대시보드 "실패 6·보류 10"이 남음 — 이전 행은 교체 이력으로 상태(failed·hold)를 유지하는 RPL-011 설계이지만, 지표 카드·실패 경고가 그 이력까지 "조치 대기" 수로 세고 있음.

## 원인(코드 확인 완료)

- 실패 카드 `TodayMetricsQuery#failed_today`: `where(status: "failed", updated_at: 오늘)` — 교체 이력 failed 행 포함
- 보류 카드 `#hold_now`: `where(status: "hold")` — 전체·기간 무관(교체 이력 hold 포함)
- 실패 경고 `WarningsQuery` L46: `where(status: "failed", updated_at: 오늘).count >= 5` — 같은 이력 포함("발송 실패가 6건 쌓였습니다" 경고)

## 수정 설계 — "같은 댓글에 이후 새 답글(posted·pending)이 있으면 해결된 것으로 제외"

- 두 쿼리에 공통 제외 조건 추가 — 같은 댓글에 자신보다 id가 크고 status가 posted·pending인 답글이 존재하면 제외(NOT EXISTS):
  ```sql
  NOT EXISTS (
    SELECT 1 FROM instagram_replies newer
    JOIN instagram_comments nc ON nc.id = newer.instagram_comment_id
    WHERE nc.id = instagram_replies.instagram_comment_id
      AND newer.id > instagram_replies.id
      AND newer.status IN ('posted', 'pending')
  )
  ```
- 적용 대상:
  1. `TodayMetricsQuery#failed_today` — 실패 카드
  2. `TodayMetricsQuery#hold_now` — 보류 카드(pending_now는 활성 1행 원칙이라 제외 불필요)
  3. `WarningsQuery` L46 failed_today — 실패 경고(지표와 수치 정합)
- 구현: SQL 문자열 조립 금지(Brakeman) — **상수 문자열 인라인 또는 Arel**. 파셜 테이블 조인이라 Arel 권장이면 Developer 판단(문자열 상수 + `where.not(상수)`는 파라미터 없어 인젝션 무관 — Brakeman이 반응하면 Arel 전환)
- 효과: "다시 생성으로 대체"된 이전 failed·hold 행은 같은 댓글에 새 posted/pending이 있어 제외 — 진짜 조치 대기만 카운트. 댓글함 이력 목록은 무변경(이력 조회와 지표 역할 분리)

## 대상 파일·Rule ID

| 파일 | 변경 |
|:---|:---|
| `app/queries/dashboards/today_metrics_query.rb` | failed_today·hold_now 제외 조건 |
| `app/queries/dashboards/warnings_query.rb` | failed_today 제외 조건 |
| `test/queries/dashboards/*_test.rb`(존재 확인 후) | 테스트 추가·갱신 |
| `PRD.md` 9.2 | 지표 정의 갱신(조치 대기 기준 명시) |

- Rule ID: DSH-002·DSH-003(경고 정합)·9.2 지표 정의 갱신

## 단위 테스트

1. 실패 행 + 같은 댓글에 이후 posted 답글 → failed_today 제외
2. 실패 행 + 이후 답글 없음 → 카운트
3. hold 행 + 같은 댓글에 이후 pending 답글 → hold_now 제외
4. hold 행 + 이후 답글 없음 → 카운트
5. 경고: 실패 6건 중 해결 5건 → 경고 미표시(1건 < 임계 5)

## 파이프라인·검증

- Standard: Phase 2(PRD) → Phase 3 Developer-lite → Phase 5 Reviewer-lite → 게이트 → Phase 9(쿼리·테스트만 — 브라우저 실측 생략)
- 리스크: 제외 조건이 댓글함 failed 필터 목록과 수치 불일치(댓글함은 이력 전체) — PRD에 역할 분리 명시
