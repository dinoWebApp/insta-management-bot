# 리뷰 기록 — ㅎㅎ 자제 + 댓글함 일괄 승인(2026-12-16)

## 1차 — CHANGES_REQUESTED

| 등급 | 내용 | 위치 |
|:---|:---|:---|
| CRITICAL 1 | 일괄 승인 버튼이 현재 필터를 POST에 전달하지 않음(button_to는 페이지 query 비상속) → 클릭 시 계정 전체 승인·자동 발송. 서비스·테스트는 필터 지원했으나 뷰→컨트롤러 전달 경로만 끊김(컨트롤러 테스트도 필터 없이 호출해 미탐지) | index.html.erb:19·comment_inboxes_controller.rb:42 |
| WARNING 1 | 보정 체인 들여쓰기 2칸 불일치(10칸 vs 8칸 — omakase 미검출) | generate_reply_service.rb:136-138 |
| WARNING 2 | pending_approval 탭이 mode를 구분하지 않아 auto 모드 pending이 탭 건수에 포함 가능(RPL-003) — 안전 방향(ApproveReplyService가 거절)이나 테스트 케이스 부재 | inbox_query.rb:117·approve_all_service.rb:23 |

통과: RPL-001 이중 방어(상태 강제·approved_at nil·건당 재검증)·SEC-004/005·Zeitwerk 공존·ㅎ 축소 멱등·체인 순서·중복 큐잉 허용(SendRepliesJob CAS 멱등)·아키텍처(액션 9줄·Service 파라미터 해시)·N+1 없음.

## 2차 — APPROVED (BLOCKER 0 · CRITICAL 0)

- CRITICAL 해소: 버튼 경로 `@filter_params.to_unsafe_h.except("page")` — to_unsafe_h는 문자열 키라 except("page") 정확(actionpack 8.1.4.1 strong_parameters.rb:394 확인)·POST query도 params에 합쳐 permit 커버·기존 탭 링크와 동일 패턴
- 전달 경로 통합 테스트(params → filter_params → ApproveAllService → InboxQuery 실검증) 확인
- WARNING 1·2 반영 확인(8칸 정렬·auto 모드 미승인 케이스 RPL-003 주석)

## 이관(백로그)

- SendRepliesJob 건당+마감 중복 큐잉 정리(기존 dashboards#approve_all 포함 — 동작 문제 없음)
- pending_approval 탭 건수에 auto 모드 pending 포함 가능(안전 방향 — 운영 관찰 항목)
