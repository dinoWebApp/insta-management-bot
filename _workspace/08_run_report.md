# Phase 8 — 실행 검증 기록 (브라우저 실측, RAILS_ENV=test 3100)

## 최종 실측 결과(전부 통과)

| 항목 | 실측 |
|---|---|
| 대시보드 부분 갱신(Drive off) | turbo-frame#dashboard_live 콘텐츠 정상("봇 상태" 등)·`reload()` 부분 교체 성공 — marker 생존(전체 리로드 없음)·60초 타이머 대기(65초) 후에도 문서 유지 — 화면 튐 없음 |
| 사이드바 "대시보드" 접근 | 댓글함 → 사이드바 클릭 → `/`·"대시보드" 정상(SW 가드가 same-origin referrer 통과) |
| PWA 시작 화면 복원 | referrer 없는 `/` 이동 → `last_path`가 댓글함이면 `/comment_inbox` 복원(1차 실측 성공)·`last_path`가 "/"면 대시보드(정상 스킵) |
| Turbo Drive | `data-turbo="false"` — 링크·폼이 전통 서버 렌더링(운영 기존 동작) — visit 실패 문제 원천 제거 |
| 이모지 지시 | 프롬프트 문장 추가 — 단위 테스트로 검증(운영 문구 관찰은 후속) |

## 진행 중 발견·수정된 결함(4차 회귀)

1. **B-1**(1차 리뷰) SW `Response.redirect` 상대 경로 TypeError → `new URL(..., origin)` 래핑
2. **C-1**(1차 리뷰) Turbo `refresh="60"`은 morph 전용 — 초 스케줄러 없음 → Stimulus `dashboard_refresh_controller`(60초 setInterval·hidden 가드)로 재구현
3. **C-2**(1차 리뷰) 프레임 내부 링크·폼 프레임 스코프 갇힘 → `data: { turbo_frame: "_top" }` 11건
4. **사이드바 대시보드 접근 불가**(Phase 8 실측) — SW 복원이 화면 안 링크까지 가로챔 → sec-fetch-site 가드(2차) → IAB에서 헤더 미전송 확인 → **referrer 기반 가드**(3차, 최종)
5. **Turbo·Stimulus 꺼짐**(Phase 8 실측) — `stimulus:manifest:update`가 index.js를 auto-generated 상대 import로 덮어써 404 → 모듈 체인 실패 → index.js bare+eager 형태 복원(2차)
6. **링크 visit 조용한 실패**(Phase 8 재실측) — Turbo Drive 부활의 부수 문제(앱이 Turbo Drive를 실사용하지 않던 구조) → `html data-turbo="false"`(4차 — Drive만 off, Frame·Stimulus는 별개 동작 실측 확인)

## 운영 배포 시 주의

- **브라우저에 캐시된 옛 SW가 있을 수 있음** — 운영 배포 후 SW는 페이지 로드 시 자동 업데이트되지만, 즉시 반영이 필요하면 홈 화면 앱 닫았다 열기·새로고침 1~2회(운영자 안내 사항)
- `stimulus:manifest:update`·`apply` 재실행 금지 — index.js가 auto-generated 형태로 덮여써져 Turbo·Stimulus가 꺼지는 결함 재발(FIX2 기록)
- 서버 재시작 전 Propshaft 매니페스트는 옛 digest — JS 소스 변경 후에는 재시작 필요(검증 함정 메모)

## 게이트(최종)

- 657 runs 2,928 assertions 0 failures 0 errors(직렬) · RuboCop 165 files 0 offenses · Brakeman No warnings
- 검증 서버 3100 종료·시드 복원 완료
