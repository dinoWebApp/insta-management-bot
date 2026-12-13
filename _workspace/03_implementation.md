
## 댓글함 모바일 카드 뷰(9.3 반응형 — 2026-12-13)

- `app/helpers/application_helper.rb`: 배지 톤 매핑을 `INBOX_BADGE_TONES`·`inbox_badge_tone(status)` 헬퍼로 추출 — 테이블 행·모바일 카드 공유
- `app/views/comment_inboxes/_row.html.erb`: 지역 `badge_tone` 해시 제거, 헬퍼 사용(동작 동일)
- `app/views/comment_inboxes/_row_card.html.erb` 신규: `data-inbox-card` 모바일 카드(사용자명+상태 배지·본문·작성 시각·게시글 캡션/열기 링크·건너뜀 사유·reply_area·row_actions) — overflow-hidden으로 문서 폭 보호
- `app/views/comment_inboxes/index.html.erb`: 테이블 wrapper에 `hidden md:block`, 카드 목록 `space-y-3 md:hidden` 추가(빈 상태 분기 유지)
- 테스트 1건 추가: 카드 1개·테이블 존재·카드 내 승인 버튼·revise 폼 단언
- 검증: 컨트롤러 테스트 27 runs 0 failures(119 assertions) · RuboCop 0 offense · zeitwerk 통과. Tailwind 재빌드 불요(기존 유틸리티만 사용)

## Phase 6 MINOR 수정(2026-12-13)

- `_row_card.html.erb` 댓글 본문 `<p>`에 `break-words` 추가 — 긴 연속 문자열이 overflow-hidden에 잘리는 것 방지(리뷰 MINOR)
- 빌드 CSS에 유틸리티 부재로 `bin/rails tailwindcss:build` 실행 후 확인. 컨트롤러 테스트 27 runs 0 failures · RuboCop 0 offense 유지
