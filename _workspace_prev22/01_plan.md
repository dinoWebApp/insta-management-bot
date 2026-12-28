# 플랜 — ㅎㅎ 자제 + 댓글함 일괄 승인(필터 조건 기반)

- 날짜: 2026-12-16 · 모드: 절약(lite) · 규모: **Standard** · 배치 이름: ㅎㅎ 자제+댓글함 일괄 승인

## 운영 실측

- 생성 답글에서 "ㅎㅎ" 남발(답글 1건에 여러 번·"ㅎㅎㅎㅎ" 길게) — "~니당/용"은 말투라 유지하되 "ㅎㅎ" 반복은 자제
- 대시보드의 일괄 승인은 전체 대상 — 댓글함에서 **필터링된 목록만** 일괄 승인 요구(필터 상태=pending_approval 탭에서 보는 목록만 일괄)

## 수정 설계

1. **ㅎㅎ 자제**(generate_reply_service.rb):
   - 시스템 프롬프트 문장 추가: "ㅎㅎ는 답글 하나에 한 번만 쓴다 — ㅎㅎㅎ처럼 늘리거나 답글에 여러 번 쓰지 않는다"
   - 후처리 규칙 `apply_laughter_cap_rule(text)`: `gsub(/ㅎ{3,}/, "ㅎㅎ")` — ㅎ 3개 이상 연속을 ㅎㅎ로 축소(결정적·멱등). apply_food_emoji_rule 앞(교정 체인에 합류)에 적용
2. **댓글함 일괄 승인**(필터 조건 기반):
   - 신규 `CommentInboxes::ApproveAllService` — InboxQuery와 동일 필터 조건으로 pending+approval 답글을 조회해 ApproveReplyService로 승인, 건수 반환. SendRepliesJob 큐잉은 컨트롤러가(기존 approve_all과 동일)
   - 기존 `dashboards#approve_all`은 유지(전체 대상) — 댓글함용과 분리
   - `comment_inboxes_controller.rb` — approve_all 액션 추가(잡 큐잉+플래시), 뷰 버튼은 승인 대기(pending_approval) 탭에서만 표시
   - 뷰 버튼은 승인 대기 탭(pending_approval)에서만 표시 — 다른 탭·전체 뷰에서는 숨김(의도치 않은 일괄 발송 방지)
3. **테스트** — ㅎ 축소·교정 체인·ApproveAllService(필터 조건·운영자 제외 유지)·컨트롤러(큐잉·플래시)

## 대상 파일

| 파일 | 변경 |
|:---|:---|
| `app/services/reply_generations/generate_reply_service.rb` | ㅎ 축소 규칙+프롬프트 지시 |
| `app/services/comment_inboxes/approve_all_service.rb` | 신규 — 필터 조건 기반 일괄 승인 |
| `app/controllers/comment_inboxes_controller.rb` | approve_all 액션 |
| `app/views/comment_inboxes/_tabs.html.erb`(또는 index) | 승인 대기 탭의 버튼 표시 |
| `test/services/reply_generations/generate_reply_service_test.rb` | ㅎ 축소 테스트 |
| `test/services/comment_inboxes/approve_all_service_test.rb` | 신규 |
| `test/controllers/comment_inboxes_controller_test.rb` | approve_all 테스트 |
| `PRD.md` 9.3·10.2 ⑤·19장 RPL-001 | 갱신(오케스트레이터) |

- Rule ID: RPL-001(승인 모드 — 승인된 것만 발송)·GEN-007(가드 순서 유지)·10.2 ⑤ 6차(ㅎ 자제)

## 검증

- 스코프: generate_reply_service_test·approve_all_service_test·comment_inboxes_controller_test
- 게이트: 전체 테스트·RuboCop·Brakeman
