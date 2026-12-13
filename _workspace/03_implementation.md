# 03 구현 기록 — "다시 생성" 비동기화(2026-12-13 운영 장애 대응)

## 변경 파일 (4개)

1. `app/jobs/regenerate_reply_job.rb` (신규) — RegenerateReplyJob. `find_by(id:)`로 답글 조회(없으면 무시), `ReplyGenerations::RegenerateReplyService.new.call(reply:)` 호출, 결과 로그. 잡 재시도 없음(AI 재시도는 GEN-010이 서비스 내 1회, 실패는 이력 행으로 남아 운영자가 재진행 가능).
2. `app/controllers/comment_inboxes_controller.rb` — regenerate 액션 비동기화. 최신 답글 조회 → `REGENERABLE_STATUSES` 외 상태(posting·posted)는 즉시 alert 거절 → `::RegenerateReplyJob.perform_later(reply.id)` 후 "진행 중" notice로 303 응답. 동기 서비스 호출·result 분기 제거. 주의: 잡 상수는 `::RegenerateReplyJob`로 최상위 참조(컨트롤러 네임스페이스 중첩 시 `ReplyGenerations::RegenerateReplyJob` NameError — zeitwerk는 통과하지만 런타임 실패).
3. `test/jobs/regenerate_reply_job_test.rb` (신규) — WebMock `stub_z_ai`로 Z.ai 스텁(외부 실호출 금지). hold 답글 1건 → perform_now → 새 pending 행 생성·이전 행 hold 이력 유지(RPL-011). 존재하지 않는 reply_id는 무시 통과.
4. `test/controllers/comment_inboxes_controller_test.rb` — regenerate 테스트 갱신: (a) `assert_enqueued_with job: RegenerateReplyJob, args:` + "진행 중" 플래시·요청 내 새 행 미생성 단언, (b) posted는 즉시 alert("발송 중이거나 발송된 답글은 다시 생성할 수 없습니다") + `assert_no_enqueued_jobs`, (c) 답글 없음 케이스 유지.

## 계약 준수

- RegenerateReplyService 무변경(REGENERABLE_STATUSES·GEN-011 경합 방어 유지, 잡에서 그대로 호출)
- PRD 9.3(백그라운드 잡·진행 중 안내·재생성 불가 즉시 거절) 반영

## 검증 결과

- `bin/rubocop`: 167 files, no offenses
- `bin/rails zeitwerk:check`: All is good
- `bin/rails test test/jobs/regenerate_reply_job_test.rb test/controllers/comment_inboxes_controller_test.rb`: 29 runs, 125 assertions, 0 failures, 0 errors, 0 skips

## 적용 Rule ID

RPL-011 · GEN-010 · GEN-011 · SEC-006(외부 API 스텁만 사용) · Turbo 규약(303)
