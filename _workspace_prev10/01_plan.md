# 01_plan.md — 댓글함 모바일 카드 뷰(가로 스크롤 제거) (2026-12-13)

## 문제
모바일(390px)에서 댓글함이 7열 테이블 + 가로 스와이프라, 수정 등 작업 버튼까지 오른쪽 스크롤이 길다.
근본 해소: 좁은 화면에서는 테이블 대신 **카드 목록**으로 바꿔 가로 스크롤 자체를 없앤다.

## 작업 (Standard — 뷰 중심 1~2파일 + 테스트)

### A. 모바일 카드 뷰 (신규 파셜 + 조건 렌더)
- `app/views/comment_inboxes/_row_card.html.erb` (신규) — 행(row: comment·post·replies·display_status)을 카드로:
  - 상단: username + 처리 상태 배지(status_badge 재사용) + 작성 시각
  - 댓글 본문(whitespace-pre-line)·게시글 캡션(truncate)
  - 답글: 기존 `_reply_area` 파셜 재사용
  - 작업: 기존 `_row_actions` 파셜 재사용(버튼 whitespace-nowrap — flex-wrap으로 흐름 배치)
  - 카드는 `rounded-xl border ... overflow-hidden`(문서 폭 보호 — 13.4 이전 모바일 교훈)
- `app/views/comment_inboxes/index.html.erb` — 행 렌더 분기:
  - 데스크톱: 기존 테이블 블록에 `hidden md:block`(또는 wrapper 조건 클래스)
  - 모바일: `md:hidden` 카드 목록(각 행 `_row_card`)
  - 빈 상태·페이지네이션·필터·탭은 그대로(이미 모바일 스택)

### B. 테스트
- `test/controllers/comment_inboxes_controller_test.rb`에 1건: 댓글함 GET 시 모바일 카드 마크업이 행 수만큼 렌더되고(마커 속성으로 판별), 데스크톱 테이블 마크업도 함께 존재한다.

## PRD 갱신 (Phase 2)
- 9장(댓글함 화면) — 모바일 카드 뷰 명시(9.3: '모바일은 카드 목록, 데스크톱은 테이블 — 가로 스크롤 없이 확인·승인'). Rule ID 신규 불요(DSH·12.5·9.3 정비)

## 위임·검증
- Standard(lite): Developer-lite(구현+뷰 테스트) → Reviewer-lite(필수) → Tester 생략(뷰 테스트 + Phase 8 브라우저 실측이 충분) → Phase 8(390px 브라우저: 가로 오버플로 0·버튼 가로 렌더·수정 폼 도달) → 배포(git-deploy — 승인 시 진행)
- 게이트: bin/rubocop · bin/rails test(전체) · Tailwind 재빌드 필요 시(신규 유틸리티 클래스 없으면 불요)
