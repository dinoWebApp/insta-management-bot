# T-INBOX 테스트 보고 (Batch D 7-P · 2026-12-12)

## 실행 결과

- 명령: `RAILS_ENV=test tmp/rt.sh bin/rails test test/controllers/comment_inboxes_controller_test.rb test/queries/comment_inboxes`
- 결과: **37 runs, 114 assertions — 27 통과 / 0 failures / 10 errors**
- 10 errors는 전부 **같은 코드 버그 1건**(아래)이 원인. 테스트 오류 0건.
- RuboCop: 생성 파일 2종 0 위반. 외부 API 실호출 0건(WebMock 가짜 응답만 사용).

## 코드 버그 (Developer 전달 필요)

**`app/controllers/comment_inboxes_controller.rb` — 키워드 불일치로 행 작업 성공·실패 플래시 경로 전반이 ArgumentError**

- `flash_after(result, 성공: "...")`로 호출(34·42·50·58·82행)하는데 시그니처는 `def flash_after(result, success_message:)`(107행). `성공:` 키워드를 받지 못해 `ArgumentError: missing keyword: :success_message`가 즉시 발생한다.
- 재현: 승인 대기 답글이 있는 상태에서 POST `/comment_inbox/:id/approve` — `ApproveReplyService`는 정상 실행되고 `SendRepliesJob`까지 큐잉되지만, 그 직후 컨트롤러가 ArgumentError로 500.
- 영향 액션: approve·revise·reject·manual·delete_posted (5개 액션의 성공·실패 양쪽). regenerate·retry_send는 flash_after를 쓰지 않아 영향 없음.
- 수정 제안: `flash_after(result, 성공:)` 쪽을 `success_message:`로 통일(또는 시그니처를 `성공:`으로). `_workspace/parallel/F8/03_implementation.md`의 성공 플래시 문구 계약과 무관.

## 테스트 목록

### test/queries/comment_inboxes/inbox_query_test.rb (13 tests — 전부 통과)

| 테스트 | Rule ID |
|:---|:---|
| 상태 탭 7종이 각 조건에 맞는 댓글만 센다(8.5 매핑·전체 건수 포함) | 8.5 |
| 각 탭 조회 시 해당 댓글만 나오고 행 표시 상태가 매핑과 일치 | 8.5 |
| 표시 상태 우선순위 — 계정주인 답변 > 답글 상태 > 건너뜀 | 8.5 |
| 거절·삭제 이력 행 보존 + 최신 답글 상태 표시 | RPL-011 |
| 알 수 없는 상태 값은 전체로 처리 | 9.3 |
| 오늘·어제·최근 7일 기간 필터(created_at 기준) | DSH-001 |
| 직접 지정 from·to 경계 날짜 포함 | 9.3 |
| from·to 한쪽만(열린 구간)·파싱 불가 값은 필터 없음 | 9.3 |
| 게시글 필터 | 9.3 |
| 검색(username·text 부분 일치·공백 strip) | 9.3 |
| 상태+기간+검색 동시 조합 | 9.3 |
| 51건 → 1페이지 50건·2페이지 1건·최신순 정렬·page=0/음수 경계 | 9.3 |
| 대댓글·계정주인 대댓글 목록 제외(최상위 1행 단위) | 9.3 |

### test/controllers/comment_inboxes_controller_test.rb (24 tests — 14 통과 / 10 errors=상기 버그)

| 테스트 | Rule ID |
|:---|:---|
| 비로그인 GET /comment_inbox → 로그인 리다이렉트 | SEC-001 |
| 비로그인 행 작업 POST → 로그인·잡 큐잉 없음 | SEC-001 |
| 목록 200·필터 세션 저장·탭 7종 렌더링 | 9.3 |
| pending 행 승인·수정·다시 생성·거절 버튼 + turbo_confirm | 9.3·13.3 |
| hold·failed·posted 행 상태별 작업 + 보류·실패 사유 표시 | 9.3 |
| 출처(AI·운영자)·거절 사유·건너뜀 사유·상태 색+텍스트 병기·열기 링크 | 12.5·9.3 |
| 빈 결과 안내 문구 | 9.3 |
| 승인 — approval pending → ApproveReplyService 위임·SendRepliesJob 큐잉·approved_at | RPL-001 | ← error(버그)
| auto 모드 답글 승인 거절 alert | RPL-001 | ← error(버그)
| 승인 대기 답글 없음 alert | — |
| 수정 — text 저장 + 직전 문구 text_history 이력 | RPL-011 | ← error(버그)
| URL 포함 문구 수정 거부(GEN-006) + 원문 유지 | GEN-006 | ← error(버그)
| 거절 — 사유 기록·rejected 마감(이력) | RPL-011 | ← error(버그)
| 알 수 없는 거절 사유 거부 | RPL-011 | ← error(버그)
| 직접 작성 — 답글 생성+즉시 승인·잡 큐잉·model nil(출처=운영자) | RPL-012 | ← error(버그)
| 활성 답글 있으면 직접 작성 차단 | GEN-011 | ← error(버그)
| 다시 생성 — 보류 답글 → Z.ai 스텁으로 새 pending 행·이전 행 hold 보존 | RPL-011 |
| 활성 답글 상태 다시 생성 실패 alert | GEN-011 |
| 답글 없으면 다시 생성 alert | — |
| 발송 완료 삭제 — Instagram DELETE 스텁 → deleted 마감 | RPL-013 |
| posted 없으면 삭제 alert + 상태 유지 | RPL-013 |
| 발송 재시도 — SendRepliesJob 큐잉 1건 | RPL-009 |
| 존재하지 않는 댓글 id → RecordNotFound alert | 9.3 |
| 행 작업 뒤 저장된 필터로 303 리다이렉트 | 9.3 | ← error(버그)

## 주의 사항

- 10 errors는 버그 수정 후 재실행만으로 통과 예상 — 테스트는 계약(03_implementation.md 플래시 문구)을 그대로 단언한다.
- regenerate 성공 테스트만 Z.ai HTTP 스텁 + `ZAi::Client.new` 싱글턴 교체 사용(외부 호출 없음). delete_posted는 graph.facebook.com DELETE 스텁.
- "승인하고 발송" 등 button_to는 Rails 8에서 `<button type=submit>`으로 렌더링된다(input이 아님).
