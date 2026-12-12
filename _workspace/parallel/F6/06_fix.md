# 06_fix.md — Phase 6 수정 2회차 (2026-12-12, 리뷰 CHANGES_REQUESTED 해소)

## 6-3 (마지막 루프 2/2 — 재리뷰 잔여 3건)

- **R-1 해소(RPL-006 겹침 실행 무효화)** — `send_replies_job.rb`: 잡 시작 때의 remaining 1회 계산을 없애고 루프 각 반복의 발송 직전마다 `HourlySentCountQuery`로 remaining을 재계산, 0 이하면 break(카운트 쿼리 1회/건 감수). `send_targets` 인자는 상한(cap)으로만 쓴다.
- **R-3 해소(target 검사 auth 결선 누락)** — `deliver_reply_service.rb#verify_target!` rescue: kind가 auth면 `mark_failed!` + `resolve_connection.mark_broken!`까지 실행하고 `:stopped`를 돌려준다(handle_failure의 auth 경로·ACC-005 결선 일치, 잡 루프도 즉시 중단).
- **R-5 해소(게시 감지 첫 시도 오인)** — 시각 기반 감지는 `retry_attempt`(잡이 `executions > 1`로 전달)일 때만 적용하고, 첫 시도는 `instagram_reply_id` 일치(직접 근거)만 인정. `confirm_posted!`(실제 시도가 있었던 행 전용)는 `time_based: true` 고정 — 기존 "임시 행 확인" 테스트 경로 유지.

검증: `RAILS_ENV=test tmp/rt.sh bin/rails test test/services/reply_deliveries test/jobs/send_replies_job_test.rb` — **38 runs, 135 assertions, 0 failures**(테스트 파일 무수정) · `bin/rubocop` 소유 9파일 0 offenses. 부작용 없음 — 시각 기반 감지 비활성화는 첫 시도에만 적용되고 confirm·재시도 경로는 그대로다.

---

(이하 6-2 내역)


지적만 최소 수정. 테스트 파일은 수정하지 않았다.

## BLOCKER

- **B1 해소** — `deliver_reply_service.rb`: `enforce_send_guards!`를 create_reply 직전에 추가(GEN-006·RPL-002). URL은 발송 도메인 상수 `URL_PATTERN = %r{(https?://|www\.)}i`(F5와 같은 패턴, delivery 내 자체 정의 — 서비스 간 결합 없음), 길이는 `setting.reply_max_length` 비교. 위반 시 발송하지 않고 `mark_hold!("가드: <사유> — 발송 직전 재검사")`로 마감(GEN-011상 hold는 비활성 — 다음 생성 가능). (b) `revise_reply_service.rb`에도 같은 URL·길이 검사 추가 — 위반 시 error 결과로 거부(text 미변경).
- **B2 해소** — `send_replies_job.rb#claim!`: pending 점유를 `InstagramReply.where(id:, status: "pending").update_all(status: "posting", updated_at: at) == 1` 원자 조건부 UPDATE로 교체. 0이면 `skipped` 결과로 건너뜀. update_all 뒤 `reply.reload`(메모리 상태·updated_at 반영 — 1차 실행에서 드러난 실버그). **`mark_posting!` 모델 메서드는 잡이 더 쓰지 않게 됐다**(모델은 건드리지 않음 — 다른 호출부 없음 확인, 7-S에서 제거 여부 판단 가능). 남는 창(기록): posting 재시도 행은 CAS를 걸지 않는다(지시 사양) — 두 실행이 같은 posting 행을 동시 재처리하면 각자 게시 확인(GET) 후 POST까지 갈 수 있다. 완전 차단하려면 posting 임대(lease) 갱신 CAS가 필요하나 기존 T-D posting 재처리 테스트와 충돌해 이번 라운드에선 지시 범위대로 두고 기록만 남긴다.

## CRITICAL

- **C1 해소** — 게시 확인을 target 검사보다 먼저: `verify_target!`이 GET 응답 1회로 ① 자기 게시 감지(`detect_posted_reply_id` — instagram_reply_id 일치 또는 점유 시각(reply.updated_at − 5분) 이후 계정주인 명의 답변) → `mark_posted!` + `record_bot_comment!`까지 실행(LRN-002 보장), ② hidden, ③ 계정주인 선답변 순으로 검사. `close_posting_rows!`(시도 소진 콜백)도 마감 전에 `DeliverReplyService#confirm_posted!`로 게시 확인을 먼저 돌려 실게시 행은 failed로 닫지 않는다.
- **C2 해소** — `DeliverReplyService`가 auth·account_restricted 실패를 `Result(state: :stopped)`로 명시 반환(RPL-010 stop 이후). 잡 루프는 `:stopped`를 받으면 즉시 break — 남은 건은 pending 유지. `setting.reload.enabled?` 판정 방식은 싱글턴 설정의 잔여 상태를 잘못 읽을 수 있어(테스트 2건 실패로 확인) 결과값 전달 방식으로 정리.

## WARNING

- **W1 해소** — `DeliverReplyService` connection 기본값을 nil로 바꾸고 `resolve_connection`에서 그 시점의 `InstagramConnection.current`를 쓴다. 잡은 connection을 넘기지 않는다(답글마다 현재 토큰). auth 실패 시 `mark_broken!`도 현재 연결 인스턴스에 기록.
- **W2 해소** — `mark_posted!` 뒤 `record_bot_comment!` 실패를 `absorb_bot_comment_failure`로 흡수(Rails.error.report, 상태 전이 없음). posted→failed 비법 전이 제거. 게시 확인 경로(C1)에도 동일 적용.
- **W3 코드 수정 없음** — F5 소유 영역, 이번 리뷰 라운드에서 M3와 별도 성능 과제로 4단계 이관 기록만.

## MINOR

- **M1 해소** — create_reply 응답 id가 빈 문자열이면 성공 확정 없음 → posting 유지 + temporary 결과(잡 재시도).
- **M2** — 코드 수정 없음(PRD 문구는 오케스트레이터 정리).
- **M3 해소(소유권 예외 적용)** — `pending_targets_query.rb`에 `where.not(author_kind: "bot")` 추가. F5 소유 파일이나 수정 지시가 이번 라운드에 명시 할당돼 최소 수정함 — F5 파형과의 중복 적용 여부는 3-S에서 확인.
- **M4 해소(소유권 예외 적용)** — `regenerate_reply_service.rb`의 `generate_for_comment` 호출을 RecordNotUnique rescue로 감싸 `failure("이미 답글이 준비되어 있습니다")` 반환(GEN-011). 동일하게 F5 소유 파일.

## 검증

- `RAILS_ENV=test tmp/rt.sh bin/rails test test/services/reply_deliveries test/jobs/send_replies_job_test.rb test/services/reply_generations test/jobs/generate_replies_job_test.rb` — **80 runs, 298 assertions, 0 failures**(수정 전 108 runs 중 지정 부분집합과 동일 범위, 테스트 파일 무수정).
- `bin/rubocop` 변경 11파일 — 0 offenses.
- 테스트 수정 불요 — B2 점유 방식 변경(CAS)으로 깨진 테스트는 없었고, 실패 6건은 모두 구현 측 문제(update_all 후 미-reload, C2 판정 방식)로 구현을 고쳐 해소했다.

## 3-S / 오케스트레이터에게

1. M3·M4는 F5 소유권 화이트리스트 밖 파일을 지시에 따라 수정했다 — F5 수정 라운드와의 이중 적용·충돌 확인 요망.
2. `InstagramReply#mark_posting!`는 이제 호출부가 없다(모델 미변경) — 유지·제거는 문서 현행화에서 판단.
3. B2 잔여 창(동시 posting 재처리의 이중 POST 가능성)은 기록만 남김 — 임대 CAS 도입은 T-D posting 재처리 테스트와의 정합 검토가 선행되어야 한다.
4. W3(이력 행 댓글 재스캔 성능)는 4단계 성능 과제로 이관.
