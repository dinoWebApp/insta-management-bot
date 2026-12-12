# T-D 테스트 보고 — 답글 발송·개입 도메인·잡 체인 (Batch C 7-P)

## 실행 결과

- 명령: `RAILS_ENV=test tmp/rt.sh bin/rails test test/services/reply_deliveries test/queries/reply_deliveries test/jobs/send_replies_job_test.rb test/jobs/collect_comments_job_test.rb`
- **50 runs, 167 assertions, 0 failures, 0 errors** — 전부 통과
- RuboCop(생성 파일 9개): no offenses

## 테스트 목록

### test/services/reply_deliveries/deliver_reply_service_test.rb (13건)
| 테스트 | Rule ID |
|---|---|
| pending 행 발송 대상 아님 — skipped·호출 없음 | RPL-001 |
| 연결 error → API 호출 없이 auth 실패 | ACC-005 |
| hidden true → 발송 없음·target_gone | RPL-004 |
| 계정주인 답변(username 일치) → 발송 없음 | RPL-004 |
| 계정주인 판정 — 계정 id 일치 | RPL-004 |
| 직전 확인 일시 오류 → posting 유지·temporary | RPL-004·009 |
| 직전 확인 토큰 무효 → 실패 마감(auth) | RPL-004 예외 |
| 발송 성공 → posted+instagram_reply_id+posted_at, 봇 답글 행(author_kind bot·parent) | RPL-007·LRN-002 |
| 봇 답글 행 중복 방지(find-or-create) | COL-002 |
| 등록 일시 오류 → posting 유지 | RPL-009 |
| 계정 제한 → 실패+봇 자동 정지(stop!) | RPL-010 |
| 토큰 무효 → 실패+mark_broken!(연결 error) | ACC-005 |
| 미분류 오류 → unknown 마감 | 10.1.1 분류표 |

### approve_reply_service_test.rb (3건) — RPL-001(승인 후 발송 잡 큐잉·approved_at 기록·status pending 유지), RPL-002(auto 승인 불가), RPL-001 예외(posted 재승인 불가·잡 미큐잉)

### reject_reply_service_test.rb (3건) — RPL-011: 사유 상수 4종 전부 rejected+사유 기록·행 보존, 미확정 사유 거부, posted 행 거부

### revise_reply_service_test.rb (2건) — RPL-011: text_history에 직전 문구 기록, posting 행 수정 거부

### create_manual_reply_service_test.rb (3건) — RPL-012(즉시 승인+발송 잡 큐잉, mode 생성 시점 기록 RPL-003), GEN-011(활성 답글 존재 시 거부·잡 미큐잉), GEN-011 경계(비활성 이력만 있으면 재생성 가능)

### delete_posted_reply_service_test.rb (3건) — RPL-13: DELETE 호출(답글 id)+deleted 마감, non-posted 거부·호출 없음, 삭제 실패 시 posted 보존

### test/queries/reply_deliveries/hourly_sent_count_query_test.rb (4건) — RPL-006: 구간 내 posted 집계, 1시간 경과 제외, 경계(1시간 전) 포함, 비 posted 상태 미집계

### test/jobs/send_replies_job_test.rb (12건)
- 재시도 구조 단언: retry_on(TransientError·RateLimitError, wait 5.minutes, attempts 3)+재던지기 raise 절 — RPL-009·GEN-012
- 연결 error 입구 가드 — 무호출 — ACC-005
- auto pending 발송 → posted — RPL-002·007
- 미승인 approval 제외·승인행만 발송 — RPL-001
- 모드 소급 없음(설정 auto 전환에도 미승인 approval 미발송) — RPL-003
- 시간당 상한 도달 → 미발송 종료 — RPL-006
- 성공 사이 sleep 1회(10~40초) — `SendRepliesJob.prepend` 기록 모듈로 실대기 없이 검증 — RPL-005
- 첫 건 실패 시 sleep 0회 — RPL-005
- 일시 오류 시도 소진 → retry_on 콜백이 posting 잔여행 failed 마감(1차 실행 시 재시도 큐잉 확인 포함) — RPL-009
- 재시도 실행 때 봇 답글 이미 존재(응답 id 일치) → posted 마감·재발송 없음 — RPL-008
- 성공 응답 미수신 임시행 → 확인에서 봇 게시 발견 시 posted 마감 — RPL-008

### test/jobs/collect_comments_job_test.rb (기존 6건 + 추가 3건, 기존 수정 없음)
- ran+봇 켜짐 → GenerateRepliesJob 큐잉 — GEN-001·잡 체인
- ran+봇 꺼짐 → 큐잉 없음 — GEN-001
- failed(한도 초과)+봇 켜짐 → 큐잉 없음 — GEN-001·COL-004

## 스텁 설계 요약

- 외부 API 실호출 0건(PRD 12.6). DeliverReplyService·DeletePostedReplyService는 `client:` 주입 가짜 클래스, SendRepliesJob은 WebMock 스텁(`stub_instagram`) + 재시도 확인 경로는 `.to_return(...).to_return(...)` 순차 응답.
- RPL-005 간격: `SendRepliesJob.prepend(Module)`로 sleep을 기록으로 대체(실제 대기 없음, teardown에서 클리어).
- retry_on은 재시도를 큐에 다시 넣으므로(perform_now가 오류를 재던지지 않음) 시도 소진은 `perform_enqueued_jobs`로 큐를 비워 검증.

## 주의 사항 (Developer 전달)

- 코드 버그 없음 — 모든 실패는 테스트 오류(가정 미스)였고 수정 후 통과.
- 참고: `SendRepliesJob`의 일시 오류는 perform 내에서 `raise Instagram::TransientError`로 재던져지지만 retry_on이 이를 잡아 재시도 큐잉으로 처리하므로 잡 실행자에게 오류가 노출되지 않는다 — 동작상 의도된 것으로 판단(문서화 필요 시 PRD 10.3 재확인).
- HourlySentCountQueryTest 등에서 답글 행마다 새 댓글이 필요하다(GEN-011 부분 유니크 인덱스 — instagram_comment_id당 활성 1행).

## 재리뷰 R-4 보강 (2026-12-12, Batch C 7-P) — 수정된 안전 경로에 단언 추가

기존 테스트 파일에 테스트 추가만(구현·공유 스텁 무수정). 화이트리스트 4파일.

| 파일 | 테스트 | Rule ID·근거 |
|:---|:---|:---|
| deliver_reply_service_test.rb | URL 포함 문구 → 발송 직전 가드 hold 마감·create_reply 미호출 | B1·GEN-006 |
| deliver_reply_service_test.rb | 최대 길이 초과(501자) → hold 마감 | B1·RPL-002 |
| deliver_reply_service_test.rb | revise가 URL 문구로 수정 → error·text 불변 | B1·GEN-006 |
| deliver_reply_service_test.rb | revise가 501자로 수정 → error | B1·RPL-002 |
| deliver_reply_service_test.rb | 직전 확인 토큰 무효 → mark_broken! + stopped 반환 | R-3·ACC-005 |
| deliver_reply_service_test.rb | 첫 시도(retry_attempt=false) — 점유 시각 이후 계정주인 답변 → target_gone 마감·봇 게시 오인 기록 없음 | R-5 |
| deliver_reply_service_test.rb | 재시도(retry_attempt=true) — 같은 응답 → posted 마감 + 봇 행 기록(LRN-002) | RPL-008·R-5 |
| send_replies_job_test.rb | 점유 경쟁 — 진행 중 다른 실행이 posting으로 넘긴 pending 행은 CAS 실패로 건너뛰고 GET·POST 0회 | B2·GEN-011·12.3 |
| send_replies_job_test.rb | 첫 건 계정 제한(368) → stop! + stopped로 break, 남은 pending 미점유 유지·발송 없음 | C2·RPL-010 |
| send_replies_job_test.rb | 발송 직전 remaining 재계산 — 기존 posted 1건·상한 2 → 1건 발송 뒤 remaining 0 break(2번째 pending 유지) | R-1·RPL-006 |
| generate_reply_service_test.rb | author_kind bot 행은 쿼리 단계 제외 — AI 호출 0건·skip 기록 없음 | M3·LRN-002·GEN-003 |
| regenerate_reply_service_test.rb | chat_json 시점에 경합 pending 행 생성(RecordNotUnique) → 예외 미노출·실패("이미 답글이 준비되어 있습니다") 반환 | M4·GEN-011 |

### 실행 결과

- `RAILS_ENV=test tmp/rt.sh bin/rails test test/services/reply_deliveries test/services/reply_generations test/jobs/send_replies_job_test.rb` — **89 runs, 341 assertions, 0 failures, 0 errors**(기존 통과분 유지 + 보강 12건 통과)
- `bin/rubocop` 수정 4파일 — 0 offenses
- 외부 API 실호출 0건 — 발송 서비스는 주입 가짜 클라이언트, 잡은 WebMock 스텁만 사용

### 구현 동작 관찰(수정하지 않고 보고만)

- R-5 첫 시도 동작은 리뷰 재리뷰 절의 기대(target_gone 마감·시각 기반 감지 비활성)와 일치했고, 재시도에서는 posted 마감 + 봇 행 기록까지 수행했다. 기대와 다른 지점 없음.
- C2에서 잡은 `:stopped`를 받아 즉시 break하며 남은 건은 CAS 미점유 pending으로 유지됨을 확인했다.
