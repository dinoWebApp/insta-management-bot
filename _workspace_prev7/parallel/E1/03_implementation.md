# Batch E — 파형 E1 구현 기록 (디자인 기반: 레이아웃·내비·공통 UI 파셜)

## 변경 파일

- `app/views/layouts/application.html.erb` — 전면 개편(좌측 고정 사이드바 + 모바일 상단 내비 + 로그인 전 중앙 정렬)
- `app/views/shared/_card.html.erb` — 신규
- `app/views/shared/_badge.html.erb` — 신규
- `app/helpers/application_helper.rb` — 신규 헬퍼 3종 + 색 토큰 상수
- 기존 화면 파일·routes·ko.yml·모델·컨트롤러·test/ 미수정 (E2~E4 소유권 준수)

## 레이아웃 구조

- 데스크톱: `<aside class="fixed inset-y-0 left-0 hidden w-60 ... md:flex">` — 로고("인스타 댓글 봇" + 인디고 IG 사각 아이콘)·`<nav aria-label="주 메뉴">` 4항목·하단 로그아웃(button_to, delete)
- 콘텐츠: `<main class="md:ml-60">` 내부 `mx-auto {content_for(:container_width) || "max-w-6xl"} px-4 py-8` — 기존 화면의 container_width 계약 유지
- 페이지 제목 슬롯: `content_for :page_title` 있으면 `h1` 표시(없으면 생략)
- 모바일(<md): `md:hidden` 상단 sticky 헤더 — 로고·로그아웃 + 가로 스크롤 내비 4항목(동일 `aria-label="주 메뉴"`)
- 로그인 전(sessions·setups): 사이드바 없는 중앙 정렬 `max-w-sm` 단일 컬럼 — 기존 로그인 전 화면 폭 계약 유지

## E2~E4 계약 (공통 파셜·헬퍼 사용법)

- 헬퍼 3종 (`app/helpers/application_helper.rb`):
  - `page_title("대시보드")` — 컨트롤러·뷰에서 호출, 레이아웃 헤더에 표시
  - `status_badge("승인 대기", tone: :warn)` / `status_badge("발송 완료", tone: :success, dot: true)` — tone: `success`(green)/`warn`(amber)/`danger`(red)/`neutral`(gray), dot은 상태점 원형 추가(13.2 색+텍스트 병기)
  - `nav_item("댓글함", comment_inbox_path, active: true)` — 내비 항목 링크, active면 인디고 배경
- 파셜:
  - `render "shared/card", title: "제목" do ... end` — title 생략 가능, 본문은 yield. `rounded-xl border border-gray-200 bg-white shadow-sm`
  - `render "shared/badge", text: "보류", tone: :warn, dot: true` — status_badge 위임

## 색 토큰 (PRD 13.1 — Tailwind 기본 팔레트, 커스텀 색 없음)

- 주색: `indigo`(600 배경 / 50 활성 내비 배경 / 700 텍스트)
- 상태: 성공 `green` · 주의 `amber` · 오류 `red` · 중립 `gray`
- 다크 모드 미구현(범위 밖)

## 검증 결과

- `bin/rails zeitwerk:check` 통과 · `bin/rubocop` 0 위반(-A로 1건 자동 수정)
- `bin/rails tailwindcss:build` 완료 — `md\:ml-60`·`w-60`·`bg-indigo-600`·`rounded-xl` 모두 산출 CSS 반영 확인
- `RAILS_ENV=test tmp/rt.sh bin/rails test` — **614 runs, 2675 assertions, 0 failures, 0 errors** (기존 전체 유지, 뷰 단언 깨짐 없음 — `nav[aria-label='주 메뉴']` 4링크·`form[action=logout]` 계약 유지)

## 주의 사항

- 모바일·데스크톱 두 nav가 같은 aria-label을 쓰며 각각 4링크를 포함 — 기존 assert_select 호환
- 페이지 제목은 E2~E4가 각 화면에서 `page_title`을 채우기 전까지는 표시되지 않음(정상)
