# 03_implementation.md — Batch C 3-S 통합 (2026-12-12)

## 결선 내용

### 잡 체인 (플랜 24~26행)

1. `app/jobs/collect_comments_job.rb` — `RunCycleService` 결과가 `ran`/`skipped`(성공 완료)이고 `BotSetting.current&.enabled?`이면 `GenerateRepliesJob.perform_later`. `failed`·`broken`·`paused`(한도 정지) 뒤에는 큐잉하지 않는다 — 다음 성공 주기가 트리거. 기존 COL-009 연결 확인 큐잉은 그대로. 사유: 사양 지정("ran 또는 skipped — failed 제외") — paused는 실패가 아니지만 새 댓글이 멈춘 상태라 생성 트리거에서 제외하고 기록에 남긴다(재검토 포인트).
2. `app/jobs/generate_replies_job.rb` — `# 3-S` 주석 자리를 실제 결선으로 교체: 생성 완료 후 `setting.mode == "auto"` && `InstagramReply.where(status: "pending").exists?`일 때만 `SendRepliesJob.perform_later`(RPL-001·002). approval 모드는 큐잉 금지 — `ApproveReplyService`·`CreateManualReplyService`의 승인이 발송을 트리거. setting nil·봇 꺼짐은 기존 가드가 즉시 종료.

### 신규 파일

- `test/fixtures/instagram_replies.yml` — 주석만 있는 빈 픽스처(테스트 DB 정리 관례). F6 기록 #4(봇 답글 행은 `instagram_comments`에 들어감)는 기존 `instagram_comments.yml`이 이미 있어 추가 불요.

## 계약 불일치 점검 결과 (수정 불요 — 전부 일치)

- F5 → F6: `GenerateRepliesJob`이 `SendRepliesJob` 존재·인자 없음·`perform` 입구 가드(연결 error·상한) 확인
- F6 → 잡: `ApproveReplyService`·`CreateManualReplyService`가 `SendRepliesJob.perform_later` 호출(일치)
- `SendRepliesJob.send_targets`의 승인 판정(`mode = 'auto' OR approved_at IS NOT NULL`)이 RPL-001·002와 일치 — approval 승인분만 발송
- 모델 전이: 양쪽 도메인 모두 `mark_posting!`·`mark_posted!`·`mark_failed!` 등 C1 시그니처(키워드 전용 `at:`) 그대로 사용. `InstagramReply.active` 범위(pending/posting/posted) 공유 일치
- F5 `Result` 구조와 결선 코드: 잡은 Result 값을 쓰지 않고 pending 존재로 판정(사양대로 — Result.skip_counts는 4단계 화면·테스트 근거)
- F5 기록의 편차(RegenerateReplyService가 pending을 `mark_hold!("다시 생성으로 대체")`로 마감 — GEN-011 유니크 방어)는 데이터 무결성 우선의 타당한 판단이라 그대로 둠(리뷰 확인 포인트로 기록)
- `config/routes.rb`·`config/recurring.yml`·`ko.yml`: 변경 불요 확인(3단계 화면·주기 트리거 없음 — 잡 체인은 수집 주기 잡이 트리거)

## 게이트 결과

- `bin/rails zeitwerk:check` — 통과("All is good!")
- `bin/rubocop` — 128 files, 0 offenses
- `RAILS_ENV=test tmp/rt.sh bin/rails test` — **382 runs, 1813 assertions, 0 failures, 0 errors, 0 skips** (C1 기록의 실패 1건은 이미 해소된 상태로 통과)
- 구현 중 문법 오류(`end` 중복) 1회 — zeitwerk가 즉시 검출, 수정 후 재통과

## 스모크 (RAILS_ENV=test runner, 외부 호출 없음)

- ① `enabled: false`에서 `GenerateRepliesJob.perform_now` — 즉시 종료(pending 0)
- ② `enabled: true` 후 가짜 후보 없이 `perform_now` — 안전 종료(pending 0, 예외 없음)
- ③ 종료 뒤 `enabled: false` 복구 완료. DB는 테스트 DB만 사용

## 완료 보고용 요약

- 잡 체인 결선 완료: 수집(ran/skipped + 봇 켜짐) → 생성(봇 켜짐) → 발송(auto + pending 존재), 승인 모드는 승인 서비스가 발송 트리거(RPL-001)
- 남은 것: 7-P 테스트 3분할(T-C·T-G·T-D), 리뷰(RegenerateReplyService pending 마감 판단 확인)
