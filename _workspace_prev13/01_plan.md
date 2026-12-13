# 플랜 — 운영 피드백: 대시보드 빔(2차 — iOS Safari 프레임 src 로드 실패)

- 날짜: 2026-12-13 · 모드: 절약(lite) · 규모: **Standard** · 배치 이름: 대시보드 프레임 방어적 재설계
- 운영 실측(2705341 배포 직후): 대시보드 "초반에는 다 보였다가 사라집니다" — 서버 렌더 콘텐츠(인라인)가 먼저 표시되고 이후 프레임 src 로드/reload가 iOS Safari에서 실패 시 Turbo가 프레임을 비우는 것으로 판단. IAB(Chromium)에서는 8초 관찰 안정 — Safari 특이 동작, 로컬 재현 불가.

## 수정 설계(방어적 재설계 — 실패 시 기존 화면 유지가 보장되는 구조)

1. `app/views/dashboards/show.html.erb` — 프레임에서 `src: dashboard_live_path` **제거**(인라인 콘텐츠만 — Turbo 자동 src 로드 없음). data-controller·target 유지.
2. `app/javascript/controllers/dashboard_refresh_controller.js` — reload() 방식을 **직접 fetch 교체**로 변경:
   - 60초 setInterval(document.hidden 가드 유지)
   - 틱마다 `fetch("/dashboard_live", { headers: { Accept: "text/html" } })` → 성공 200이면 `DOMParser`로 응답 파싱 → `turbo-frame#dashboard_live` 추출 → 현재 프레임의 내용 교체
   - **실패(네트워크·파싱 실패) 시 아무것도 하지 않음** — 기존 화면 유지(사라짐 원천 차단)
   - 일반 fetch(mode cors)라 SW의 navigate 분기와 완전 무관
3. `app/controllers/dashboards_controller_test.rb` — 프레임 src 단언 제거(대신 src 속성 없음 단언), /dashboard_live 200·프레임 존재 단언 유지
4. `config/routes.rb`·`public/sw.js` — 무변경(dashboard_live 라우트는 fetch 대상으로 유지, SW는 이전 배치 가드 유지)
5. `PRD.md` 9.2 — 부분 갱신 방식 갱신(src 자동 로드 대신 Stimulus 직접 fetch·실패 시 유지)

## 대상 파일

| 파일 | 변경 |
|:---|:---|
| `app/views/dashboards/show.html.erb` | src 제거 |
| `app/javascript/controllers/dashboard_refresh_controller.js` | fetch 교체 방식 |
| `test/controllers/dashboards_controller_test.rb` | 단언 갱신 |
| `PRD.md` 9.2 | 문서화(오케스트레이터) |

- Rule ID: DSH-001(오늘 기준 유지)·9.2(부분 갱신 — 실패 시 유지 명시)

## 파이프라인·검증

- Standard: Phase 2(PRD) → Phase 3 Developer-lite → Phase 5 Reviewer-lite → 게이트 → Phase 8 실측(갱신 동작·fetch 실패 시 유지 시나리오) → Phase 9
- 리스크: iOS 실측은 배포 후 운영자 확인 — 단, 어떤 실패 경로에서도 기존 화면이 유지되는 구조라 최악이 "갱신 지연"임
