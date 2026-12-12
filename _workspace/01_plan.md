# 01_plan.md — PWA 적용 (2026-12-12)

## 작업 범위
인스타 댓글 봇 웹앱을 PWA로 만든다: 설치 가능(홈 화면 아이콘·standalone)·정적 자산 캐시(재방문 속도).
기존 기능·Rule ID 로직 변경 없음 — 프레젠테이션·정적 자산 계층만.

## 대상 파일 (Developer-lite 위임)
| 파일 | 작업 |
|---|---|
| `public/manifest.webmanifest` (신규) | name 인스타 댓글 봇·short_name·start_url "/"·display standalone·theme_color #4f46e5(indigo-600)·background_color #f9fafb(gray-50)·icons 192/512 |
| `public/sw.js` (신규) | 최소 서비스 워커: 같은 오리진 GET만 캐시 — `/assets/*`(digest URL, cache-first)·네비게이션은 network-first(오프라인 시 캐시된 마지막 화면 또는 기본 응답). POST·`/up`·외부 경로 캐시 금지. SEC-004 비밀값 미포함 |
| `app/views/layouts/application.html.erb` | head에 manifest link·theme-color·apple-touch-icon·`apple-mobile-web-app-capable`·`apple-mobile-web-app-status-bar-style` 추가 + SW 등록 인라인 스크립트(또는 Stimulus 컨트롤러 — Developer 판단, 컨벤션은 Stimulus) |
| `public/icon-192.png`·`public/icon-512.png`·`public/apple-touch-icon.png` (신규) | 기존 `public/icon.png`(512×512)에서 `sips`로 리사이즈(macOS 네이티브 — image_processing 젬 없음) |
| 로그인 전 화면(`sessions/new` 등이 쓰는 레이아웃) | 공유 레이아웃을 쓰므로 자동 적용 — 별도 수정 없음 |

## 관련 PRD 절·Rule ID
- PRD 12장 비기능(사용성)·13장 디자인 가이드 — Phase 2에서 'PWA' 절 신설(매니페스트·SW 범위·iOS standalone·캐시 정책 문서화)
- 비즈니스 로직 변경 없음 — 신규 Rule ID 불요. SEC-004(SW·매니페스트에 비밀값 없음)·12.5 준수 확인만
- AGENTS.md 기술 스택에 PWA 요소 한 줄 추가

## 검증
- Developer: `bin/rails test test/controllers/`(뷰 통합 — manifest link·메타 존재)·`/manifest.webmanifest`·`/sw.js` 200 request 테스트·`bin/rubocop`·`bin/rails zeitwerk:check`
- Tester-lite: 통합 보강(아이콘 파일 존재·manifest JSON 파싱·SW 등록 경로)
- Phase 8 실행 검증: 테스트 서버(3100)에서 `/manifest.webmanifest`·`/sw.js` 200·head 태그 렌더 확인

## 위임·파이프라인
- **Full** (lite): Developer-lite(구현+단위 테스트) → Reviewer-lite(필수) → Tester-lite(통합) → Phase 8 실행 검증 → 배포(git-deploy — 플랜에 명시, 승인 시 진행)
- 배포: 커밋·푸시·`bin/kamal deploy`까지 포함해 진행(운영 반영이 이 작업의 목적 — 플랜 승인이 그 요청을 포함한다)

## 리스크
- SW 캐시가 낡은 HTML을 보여줄 위험 → 네비게이션 network-first로 회피, assets는 digest라 안전
- iOS standalone에서 세션·쿠키 동작은 실기기 확인 몫(운영자)
- Tailwind 빌드 불요(레이아웃 head만 수정 — 신규 유틸리티 클래스 미사용)
