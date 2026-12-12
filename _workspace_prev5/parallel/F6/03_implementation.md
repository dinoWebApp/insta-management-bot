# 03_implementation.md — F6 답글 발송·운영자 개입 도메인 (Batch C 3-P, 2026-12-12)

## 변경 파일 (전부 신규)

- `app/services/reply_deliveries.rb` — 네임스페이스 + `Result` Struct(state: ok/skipped/temporary/failed/error)
- `app/services/reply_deliveries/deliver_reply_service.rb` — 1건 발송(직전 확인·등록·봇 답글 행 저장·실패 분류)
- `app/services/reply_deliveries/approve_reply_service.rb` — RPL-001 승인(pending + approval 모드만)
- `app/services/reply_deliveries/reject_reply_service.rb` — RPL-011 거절(`REJECT_REASONS` 상수 4종)
- `app/services/reply_deliveries/revise_reply_service.rb` — RPL-011 문구 수정(text_history 보존)
- `app/services/reply_deliveries/create_manual_reply_service.rb` — RPL-012 직접 작성(생성 시점 mode 기록 + 즉시 승인)
- `app/services/reply_deliveries/delete_posted_reply_service.rb` — RPL-013 발송 완료 답글 삭제
- `app/queries/reply_deliveries/hourly_sent_count_query.rb` — 직전 1시간 posted 수(RPL-006)
- `app/jobs/send_replies_job.rb` — 배치 발송 잡(retry_on TransientError·RateLimitError, 5분 × 3회)

## 실패 분류 처리 표 (10.1.1 · Instagram.reply_failure_kind)

| failure_kind | 행 처리 | 추가 결선 |
|:---|:---|:---|
| `target_gone` | `mark_failed!` | 없음 — 재시도 없음(RPL-004 위반 포함: 숨김·계정주인 선답변) |
| `account_restricted` | `mark_failed!` | `setting.stop!` — RPL-010 전용 결선(봇 자동 정지, `mark_broken!` 경로와 분리) |
| `auth` | `mark_failed!` | `connection.mark_broken!` → `recompute_status!`가 봇 정지(ACC-005 기존 결선) |
| `temporary` | **posting 유지**(마감하지 않음) | 잡이 retry_on으로 5분 뒤 재시도(RPL-009) |
| `unknown` | `mark_failed!` | 없음 |

직전 확인(RPL-004) 단계 오류는 일시 분류만 temporary로 돌려 posting을 유지하고, 그 외는 분류값 그대로 마감한다.

## 재시도 설계

- 서비스: `temporary` 결과만 반환하고 posting 유지. 성공은 응답 id 확인 후에만 `mark_posted!`(RPL-007) + `InstagramComment` find-or-create(`author_kind: "bot"`, `parent_id` = 대상 댓글, `collected_with_bot_on: true`, RecordNotUnique rescue — COL-002 패턴, LRN-002).
- 잡: retry_on `attempts: 3`이 마지막에 posting 잔여 행을 `mark_failed!(kind: "temporary")`로 마감. perform 마지막에 미확정 temporary가 남으면 `raise Instagram::TransientError`로 재시도 트리거(2단계 교훈 — 재던지기 절이 있어야 retry_on이 동작). 재실행 때 posting 행을 대상에 다시 포함해 이어서 처리.
- RPL-008 재시도 전 게시 확인: `client.comment`의 replies에서 `instagram_reply_id` 일치, 없으면 시도 시각(−5분 오차) 이후 계정주인(from username 대소문자 무시·계정 id) 답변 → `mark_posted!`. 확인 실패는 재시도 흐름 유지.
- 간격(RPL-005): 성공 발송 사이에만 `sleep(rand(10..40))` — 첫 건·실패·temporary 뒤에는 대기 없음.
- 입구 가드: 연결 없음·`computed_status == "error"`면 발송 중단(ACC-005), 상한 도달 시 그대로 종료(RPL-006 — 다음 트리거에 이어서).

## 자체 검증

- `bin/rubocop` 대상 9파일 — 0 offenses. 전체 테스트·zeitwerk·서버는 병렬 규칙상 미실행(7-P·3-S 몫).

## 3-S에게 넘길 결선 요청

1. `config/locales/ko.yml` — 서비스 결과 문구(거절 사유 라벨 등)를 화면용으로 옮길지 여부. 현재 거절 사유 라벨은 `RejectReplyService::REJECT_REASONS` 상수로 도메인 내 관리.
2. 잡 체인: `CollectCommentsJob` 성공 완료 + `BotSetting.enabled?` → `GenerateRepliesJob`, 생성 완료 + auto 모드 pending → `SendRepliesJob.perform_later`(플랜 26행). F5 파일과 함께 결선.
3. `routes`·`recurring.yml` — F6은 화면·주기 트리거가 없어 변경 불요(예상). 4단계 F8이 서비스 진입점을 호출.
4. 봇 답글 행 생성이 `instagram_comments`에 행을 추가한다 — T-D 테스트에서 이 테이블용 빈 fixture 여부 확인 필요.
