# 구현 기록 — ㅎㅎ 자제 + 댓글함 일괄 승인(2026-12-16 · 절약 모드 Standard)

## 변경 파일

| 파일 | 변경 |
|:---|:---|
| `app/services/reply_generations/generate_reply_service.rb` | ㅎㅎ 1회 한정 프롬프트 지시 + `apply_laughter_cap_rule`(gsub /ㅎ{3,}/→"ㅎㅎ" — 결정적·멱등). 체인: 오타 교정 → ㅎ 축소 → 멘션 복원(SEC-005) → 음식 이모지 → 가드. 8칸 정렬(리뷰 WARNING 1) |
| `app/queries/comment_inboxes/inbox_query.rb` | 공개 진입점 `comments_for_status(status)`(→ private filtered_scope 위임 — 필터 로직 단일 정의) |
| `app/services/comment_inboxes.rb` | 신규 네임스페이스 파일(Zeitwerk — `zeitwerk:check` 통과) |
| `app/services/comment_inboxes/approve_all_service.rb` | 신규 — 상태 강제 pending_approval(filters에서 status·page 제거)·approved_at nil 한정(재승인 방지)·find_each × ApproveReplyService(건당 재검증)·Result(approved_count) |
| `config/routes.rb` | `post "comment_inbox/approve_all", as: :approve_all_comment_inbox` 1줄(:id 루프 앞) |
| `app/controllers/comment_inboxes_controller.rb` | `approve_all` 액션(9줄 — 서비스 호출·SendRepliesJob 큐잉·notice/alert·redirect_with_* 세션 필터 보존) |
| `app/views/comment_inboxes/index.html.erb` | 승인 대기 탭 && total_count > 0에서만 "승인하고 발송(N건)" button_to — **경로에 현재 필터 전달 `approve_all_comment_inbox_path(@filter_params.to_unsafe_h.except("page"))`**(리뷰 CRITICAL 1 해소 — button_to는 페이지 query를 상속하지 않음)·turbo_confirm·turbo_frame _top |
| 테스트 3파일 | generate_reply ㅎ 축소 3건·approve_all 서비스 8건(필터·운영자 제외·재승인 방지·상태 강제·auto 모드 미승인 RPL-003)·컨트롤러 4건(SendRepliesJob 큐잉·플래시·**필터 전달 통합** — A만 승인 B nil) |

## 리뷰 루프

- 1차 CHANGES_REQUESTED — **CRITICAL 1**: 버튼 경로가 필터 미전달 → 전체 승인 위험. WARNING 2(들여쓰기·auto 테스트)
- 2차 **APPROVED** — CRITICAL 해소(to_unsafe_h는 문자열 키라 except("page") 정확 — actionpack 8.1.4.1 확인)·전달 경로 통합 테스트 확인

## 결정 사항

- 대시보드 `dashboards#approve_all`(전체)과 댓글함 버전(필터 조건) 분리 유지
- SendRepliesJob 중복 큐잉(건당+마감)은 기존 대시보드 패턴과 동일·잡 멱등(CAS claim!) — 백로그 정리 후보
- PRD 갱신은 오케스트레이터가 직접(9.3 일괄 승인 행·10.2 ⑤ 6차)
