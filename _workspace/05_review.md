# 05_review.md — Batch C(3단계 F5·F6) 리뷰 (2026-12-12, 절약 모드 읽기 전용)

## 판정: CHANGES_REQUESTED

BLOCKER 2 · CRITICAL 2 · WARNING 3 · MINOR 4. 테스트 재실행(지정 부분집합 108 runs 371 assertions) 통과, 테스트 품질·아키텍처 방향·계약 열 구조는 양호. 공개 발송 안전 계층(가드 이중화·동시 발송 방어)에서 2건의 BLOCKER 발견.

## 지적 목록

### BLOCKER

- **B1. 발송 경로 가드 부재 — GEN-006·RPL-002·12.2·PRD F5 371행(372~378 수용조건)**
  `app/services/reply_deliveries/deliver_reply_service.rb:63-72`(deliver!) — create_reply 직전에 URL·길이 가드를 다시 통과시키지 않는다. PRD F5 구현 방식: "가드는 발송 직전에도 한 번 더", 수용조건: "URL이 포함된 답글은 어떤 경로로도 발송되지 않는다", 12.2: "자동 모드에서도 발송 가드(F5)를 통과한 답글만 발송한다".
  실제 구멍 경로: (a) 생성 잡 가드 재시도 창 — 첫 응답이 URL 포함이면 pending 행이 URL 문구인 채 두 번째 Z.ai 호출(수 초) 동안 방치되고, 이 창에 동시 트리거된 SendRepliesJob(auto 잔여 재시도 실행·승인 트리거)이 그대로 발송한다. (b) `ReviseReplyService`(revise_reply_service.rb:12-17) — pending 문구를 URL·길이 초과로 고쳐도 무검증으로 승인·발송된다.
  수정: DeliverReplyService가 create_reply 직전 URL 패턴(`ReplyGenerations::GenerateReplyService::URL_PATTERN` 공유 또는 발송 도메인 상수)과 최대 길이를 검사하고, 위반 시 발송하지 않고 hold(가드 사유)로 마감한다. 가드 로직은 서비스 간 복제를 피하고 한 곳으로 모은다.

- **B2. 발송 잡 동시 실행 시 같은 답글 2회 공개 게시 — GEN-011·12.3·PRD F6 수용조건(423행)**
  `app/jobs/send_replies_job.rb:71-76`(deliver) — `reply.mark_posting! unless reply.status == "posting"`은 조건부 원자 갱신(CAS)이 아니라 읽은 뒤 쓰는 방식이라, 두 실행이 같은 pending 행을 각각 posting으로 넘기고 각각 create_reply한다. `config/queue.yml` workers.threads: 3이라 동시 실행은 실재 가능: (a) 재시도 깨어남(5분 뒤)과 다음 수집 주기 체인 실행의 겹침 — 운영자 개입 없이 발생, (b) 연속 승인 2회·승인과 수집 체인의 겹침. 12.3: "연속 클릭, 동시 요청, 재시도 어느 경우에도 답글이 두 번 게시되지 않는다" 직접 위반. 부분 유니크 인덱스는 행 2개만 막지 같은 행의 2회 POST는 막지 못한다. 같은 원인으로 시간당 상한(RPL-006)도 동시 실행 간 remaining이 독립 계산돼 초과 가능.
  수정: 점유를 원자적 조건부 UPDATE로 — `InstagramReply.where(id: reply.id, status: "pending").update_all(status: "posting", updated_at: Time.current) == 1`일 때만 발송(0이면 건너뜀). posting 재시도 행은 재전송 직전에 `detect_posted_reply`를 먼저 돌려 게시분을 posted로 마감한 뒤 미게시만 재시도한다.

### CRITICAL

- **C1. 게시됐는데 미확정인 행의 재시도 마감이 failed(target_gone) — RPL-008·PRD F6 416행·LRN-002 파급**
  `deliver_reply_service.rb:43-61`(verify_target!) + `send_replies_job.rb:53-58`(close_posting_rows!) — create_reply 타임아웃(실제로는 게시됨) 후 confirm_posted!가 확인에 실패하면 재시도 실행이 posting 행을 verify_target!으로 통과시키고, owner_replied?가 봇의 자기 답변(계정주인 명의)을 발견해 "계정주인이 이미 답변했습니다" target_gone으로 **failed** 마감한다. PRD는 "재시도 전에 ... 이미 게시됐는지 확인해 게시됐으면 '발송 완료'로 마감"을 요구. 결과: 공개 게시된 답글이 failed로 기록되고 record_bot_comment!가 실행되지 않아 수집이 그 답글을 author_kind=owner로 저장 → LRN-002(봇 답글 학습 제외) 우회 위험. 시도 소진 시 close_posting_rows!도 실게시 행을 failed(temporary)로 닫는다.
  수정: posting 상태로 재전송하러 온 행을 verify_target!에서 owner 게시로 발견하면(시도 시각 이후 조건 — `SendRepliesJob.detect_posted_reply` 로직을 서비스로 이동해 재사용) mark_posted!로 마감하고 record_bot_comment!까지 실행한다.

- **C2. 계정 제한(368) 후 같은 배치의 나머지 발송이 계속된다 — RPL-010·12.2(983행)**
  `app/jobs/send_replies_job.rb:33-42` — handle_failure가 account_restricted에서 `setting.stop!`을 하고 Result(:failed)를 돌려주지만, 잡 루프는 break 없이 남은 send_targets를 계속 발송한다. 12.2: "계정 제한 오류가 발생하면 즉시 멈추고 ... 자동 발송을 하지 않는다" — 정지 선언 뒤 같은 배치의 자동 발송 지속은 정지를 무력화하고 스팸 판정을 악화시킨다.
  수정: deliver 결과가 계정 제한(또는 `setting.reload.enabled? == false`)이면 루프를 중단하고 잡을 마친다.

### WARNING

- **W1. 배치 중 토큰 교체 미흡수 — ACC-007, `send_replies_job.rb:23` + `deliver_reply_service.rb:4·122-124`**
  주석은 "답글마다 현재 연결의 토큰으로 새로 만든다 — 배치 중 토큰 교체를 자연 흡수"라고 하나, 잡이 `InstagramConnection.current`를 배치 시작 때 1회 로드해 같은 인스턴스를 끝까지 넘긴다. 교체돼도 낡은 토큰으로 발송하고, auth 실패 시 mark_broken!이 새 토큰의 정상 연결을 error로 덮을 수 있다. deliver마다 current를 다시 읽거나 루프에서 reload.

- **W2. mark_posted! 뒤 record_bot_comment! 실패가 posted 행을 failed로 뒤집는다 — `deliver_reply_service.rb:69-70`**
  create_reply 성공(응답 확인) 후 mark_posted!까지 했는데 record_bot_comment!이 예외를 던지면 handle_failure가 같은 행을 mark_failed!한다(posted→failed는 8.4·11.3 전이 밖). 실게시·기록 불일치. record_bot_comment!을 begin/rescue로 흡수(로그만)하거나 posted 전이 이후 실패로 상태를 되돌리지 않게 한다.

- **W3. 매 주기 전체 댓글 재스캔 — `pending_targets_query.rb:14-17` + `generate_reply_service.rb:46-49`**
  이력 행(hold·failed·rejected·deleted)만 있는 댓글은 skip 기록이 없어 쿼리에서 빠지지 않고, 서비스 `exists?`로 매 주기 건너뜀만 반복한다. 댓글이 쌓이면 주기마다 전 행 스캔 + 댓글당 쿼리. 쿼리에서 비활성 답글 보유 행을 NOT EXISTS로 좁히면 해소(기능 변화 없음).

### MINOR

- **M1.** `instagram/client.rb:96-101` — create_reply 응답에 id가 없으면 `""`가 반환돼 `instagram_reply_id: ""`로 posted 기록 가능. 빈 id면 실패(ResponseError)로 보는 방어 추가.
- **M2.** PRD F5 370행의 "ai_response 실패" vs 구현의 `failure_kind=unknown+메시지`(`generate_reply_service.rb:180-188`) — 11.3 계약 부합이지만 용어 불일치. 문서 현행화 권장.
- **M3.** 봇 답글 행(author_kind=bot, `deliver_reply_service.rb:76-88`)도 다음 주기 PendingTargetsQuery에 걸려 "방문자 대댓글" skip 기록이 남는다 — 무해하나 8.5 표시 근거 오염. author_kind=bot·owner 행을 쿼리에서 제외 권장.
- **M4.** `RegenerateReplyService` 동시 2회 호출 시 둘 다 pending→hold 마감 후 새 행 생성 경합으로 RecordNotUnique 무처리(DB는 보호됨). 4단계 컨트롤러 연결 시 422 응답으로 처리 필요.

## 1-hop 확인 내역

- 잡 체인: `CollectCommentsJob`(ran/skipped+enabled) → `GenerateRepliesJob`(enabled) → `SendRepliesJob`(auto+pending) — RunCycleService outcome 라벨(ran·skipped·failed·paused·broken)과 일치. approval 큐잉 금지·승인 서비스가 트리거(RPL-001) 확인.
- RPL-001: `send_targets`의 `mode='auto' OR approved_at IS NOT NULL` + 행별 mode 스냅샷(RPL-003) — 테스트가 미승인 approval 행 미발송·설정 전환 무소급을 고정. 통과.
- GEN-011: 부분 유니크 인덱스(schema.rb 확인) + CreateManualReplyService 이중 방어(active 검사 + RecordNotUnique rescue) + RegenerateReplyService pending→hold 선마감. 생성 경로는 보호됨(발송 경로는 B2).
- LRN-002: `record_bot_comment!`(author_kind=bot·collected_with_bot_on=true) + 수집 `update_comment!` 갱신 열(text·like_count·hidden·last_seen_at·deleted_on_instagram만) — skip_reason·author_kind 덮지 않음 확인.
- RPL-004: verify_target!이 create_reply 앞에 순서대로 존재(숨김·운영자 답변 검사). 통과.
- RPL-007: mark_posted!은 성공 응답 id 확인 뒤에만. 통과(W2 예외 경로만 지적).
- RPL-010: handle_failure account_restricted → mark_failed + `BotSetting.stop!`(발송 도메인 전용 결선, PRD 416행 부합). posting 유지 재시도와 상호작용 없음(행은 failed). 배치 지속만 C2.
- 10.1.1 분류표↔`reply_failure_kind`: 368→account_restricted·190/102→auth·1/2/4/17/32/613/80002→temporary·미분류→unknown·네트워크→temporary — client_test가 실분류를 단언. 통과.
- 키워드 전용 인자: 전이 메서드 전부 키워드 전용 + 모델 테스트가 ArgumentError까지 고정(T-G 결함은 수정 확인, `generate_reply_service.rb:207`).
- SEC-005: 프롬프트 전 섹션 mask_mentions, 방문자 아이디 미포함("운영자/방문자" 라벨). 통과.
- 재시도 상한: 생성 AI 1회(GEN-010)·비재시도 4종 분리(GEN-012)·발송 5분×최대 2회(attempts: 3)·재던지기 절 존재. 통과.
- 아키텍처: 서비스가 params/Current 미수신, 컨트롤러 변경 없음, 상수 freeze, MVC 방향 정상.

## 검증·통과 사항

- `RAILS_ENV=test tmp/rt.sh bin/rails test`(모델·생성·발송 서비스·잡·쿼리 8파일): **108 runs, 371 assertions, 0 failures**. 테스트는 형식적 단언이 아니라 상태 전이·호출 순서(client.calls)·WebMock 요청 단언으로 실동작을 고정함. 공유 스텁(external_api_stubs) 미수정.
- 전체 게이트(503 runs·rubocop 0·zeitwerk·brakeman 0)는 오케스트레이터 통과 기록 신뢰.

## 검증하지 않은 것

- 외부 API 실호출 없음(PRD 12.6) — 동시 실행(B2)은 코드·queue.yml 근거의 정적 판정이며 실제 재현 미수행.
- 4단계 화면·컨트롤러(미구현)에서의 서비스 호출부, 운영 Solid Queue에서의 잡 겹침 빈도 실측.
- 실제 Instagram 응답의 `replies` 필드 지연(전파 지연) — RPL-008 감지 신뢰도는 14장 #6 실계정 확인 대역.

---

# 재리뷰 (2026-12-12, 2회차 — 수정분 검증, 절약 모드 읽기 전용)

대상: `_workspace/parallel/F6/06_fix.md`(1차 BLOCKER 2·CRITICAL 2·WARNING 3·MINOR 4 해소분). 테스트 파일 무수정 원칙 하에 코드만 수정됨.

## 절별 검증

1. **B1 — 해소(통과)** `deliver_reply_service.rb:36-37·94-102` — `enforce_send_guards!`가 `deliver!`(create_reply) 직전에 URL(`URL_PATTERN = %r{(https?://|www\.)}i`)·최대 길이(`setting.reply_max_length`)를 검사하고 위반 시 `mark_hold!`(가드 사유) + skipped로 마감 — hold는 비활성이라 재발송 루프 없음. `revise_reply_service.rb:8·19-20`도 동일 상수·길이 검사로 위반 문구 수정을 거부(text 불변). 패턴은 F5 `GenerateReplyService::URL_PATTERN`(generate_reply_service.rb:26)과 문자 단위 동일 — 부분 커버 없음. 실체 확인: `CreateManualReplyService`는 생성 시 가드가 없어 발송 직전 가드가 유일 방어 — 이번 수정이 실제로 닫은 경로다.
2. **B2 — 주 경로 해소, 잔여 창은 아래 R-1·R-2** `send_replies_job.rb:86-91` — pending 점유가 `where(id:, status: "pending").update_all(status: "posting") == 1` 원자 CAS, 0이면 skipped. 같은 pending 행 이중 POST(1차 B2의 (a) 재시도·수집 체인 겹침, (b) 연속 승인 겹침)는 닫힘. update_all 뒤 `reply.reload`(79행)로 게시 감지 기준 시각·상태 반영.
3. **C1 — 해소(통과)** `deliver_reply_service.rb:65-90` — GET 1회로 `mark_posted_from!`(detect → mark_posted! + record_bot_comment!)을 hidden·owner_replied? 검사보다 먼저 실행. 시도 소진 마감 `close_posting_rows!`(send_replies_job.rb:56-62)도 `confirm_posted!` 선행 — 실게시 행을 failed로 닫지 않고 LRN-002 봇 행 기록까지 수행.
4. **C2 — 해소(통과, 관찰 1건)** auth·account_restricted가 `Result(:stopped)`로 반환되고 루프가 즉시 break(`send_replies_job.rb:40`) — 남은 건은 미점유 pending 유지, 실패 행은 failure_message 기록. `setting.reload.enabled?` 제거의 손해: 운영자가 배치 중 봇을 꺼도 현재 배치는 완주(수십 분) — 모드 전환 소급 금지(RPL-003) 계열의 허용 범위로 판정, 규칙 위반 없음. 보수적 옵션(루프에서 enabled? 재확인 break)은 3-S 검토 가능.
5. **M3·M4(F5 파일 이중 적용) — 충돌 없음** `pending_targets_query.rb:16` `where.not(author_kind: "bot")` — author_kind는 NOT NULL(db/schema.rb:65)이라 NULL 누락 함정 없음, 쿼리 레벨 제외라 AI 호출 없음(GEN-003 — 실제 대상 댓글의 건너뜁 기록은 유지). `regenerate_reply_service.rb:20-25` RecordNotUnique rescue — pending→hold 선마감·활성 충돌·posted 재생성 금지 등 T-G 기존 7개 단언 의미 유지(GEN-011 이중 방어로 일관).
6. **W/M 잔여** W1 해소 — 잡이 connection을 넘기지 않고(`send_replies_job.rb:81`) 서비스가 답글마다 `InstagramConnection.current`(잔여 미시창만 R-6). W2 해소 — `absorb_bot_comment_failure`(deliver_reply_service.rb:114·125·160-165) Rails.error.report만 하고 전이 없음, 게시 감지 경로에도 동일. M1 해소 — 빈 id → temporary(posting 유지) → 재시도 때 게시 감지로 회수. W3·M2 — 코드 수정 없음 확인·4단계/문서 이관 기록 확인.

## 신규 발견·잔여 판정

- **R-1. CRITICAL — 시간당 상한(RPL-006·12.2)이 겹치는 실행에서 실질 미적용** `send_replies_job.rb:24-30`
  remaining을 잡 시작 때 1회 계산한다. 수집 주기 기본 1분(`collection_interval_minutes` 기본값, recurring 매분 큐잉)이고 체인은 ran/skipped + enabled면 GenerateRepliesJob → pending 존재 시 SendRepliesJob을 다시 큐잉한다. 발송 간격 10~40초(RPL-005) 때문에 하나의 실행은 수 분 지속되므로, 백로그가 상한(기본 20)을 넘는 순간(첫 가동 시 수집 분량·댓글 몰림) 매분 새 실행이 앞 실행이 아직 점유하지 않은 pending 행을 CAS로 가져가 함께 발송한다 — CAS는 같은 행의 이중 POST만 막지 총량을 막지 않는다. 결과: 1시간 발송 총량이 백로그 크기만큼 상한을 초과한다(백로그 40이면 2배). 스팸 방지가 목적인 상한의 실질 무효화로 규칙 명백 위반.
  최소 수정: 루프에서 각 발송 직전 `remaining = setting.hourly_send_limit - ReplyDeliveries::HourlySentCountQuery` 재계산, 0 이하면 break(행당 count 쿼리 1회 — 비용 미미). 대안: 실행 단위 단일 비행 잠금. 기존 "시간당 상한 도달" 테스트와 호환(시작 시 0이면 루프 미진입 — send_replies_job_test.rb:111).
- **R-2. WARNING — posting 행 동시 재처리의 이중 POST 잔여 창** `send_replies_job.rb:87`
  posting 행은 CAS 없이 재처리된다(`return true if reply.status == "posting"`). 두 실행이 같은 posting 행을 겹쳐 처리하면 각자 verify_target GET → 감지 실패(대댓글 전파 지연 — PRD 14장 #6 확인 대역) → 각자 POST까지 갈 수 있다. 성립에 ①선행 일시 실패로 posting인 행 ②두 실행 겹침(워커 3스레드·retry 5분 간격·매분 체인 트리거로 실재 가능) ③감지 실패의 3조건 정렬이 필요해 BLOCKER가 아닌 WARNING으로 판정 — 1차 B2의 무방비 pending 경로와 달리 감지 선행(C1)이 창을 이미 축소했다. 완전 차단은 posting 임대 CAS(updated_at 비교 조건부 UPDATE 또는 attempts 열)이며 T-D posting 재처리 테스트와의 정합 검토를 3-S에서 선행해 도입 권장. 아울러 `close_posting_rows!`는 타 실행이 처리 중인 posting 행도 마감할 수 있다(mark_posted!가 나중에 이기면 최종 상태는 자기 교정).
- **R-3. WARNING — verify_target!의 auth(190) 경로가 mark_broken!·정지 없이 배치를 계속 소진** `deliver_reply_service.rb:83-90`
  발송 직전 GET에서 토큰 무효면 행만 failed(auth)로 마감하고 `failed` 반환 — handle_failure의 auth 경로(mark_broken! + stopped → break, 179-182행)와 불일치. 남은 건이 매행 GET 실패로 소진되고 ACC-005 결선은 다음 수집 주기에야 걸린다(1주기 지연 자기 치유 — 공개 발송은 없음). GET의 auth도 mark_broken! + stopped로 통일 권장.
- **R-4. WARNING(테스트 공백 — 7-P 제안, 결함 아님)** 이번 신규 안전 경로에 단언이 없다: B1 발송 직전 가드(URL·길이·hold 마감)·revise 가드·C2 stopped break·M3 쿼리 필터·M4 RecordNotUnique·R-2 posting 동시 재처리. 테스트 무수정 원칙 준수로 인한 예상 공백 — Tester(7-P) 중점 영역으로 전달.
- **R-5. MINOR — 게시 감지 시각 경로가 첫 시도에도 적용** `deliver_reply_service.rb:129-140`
  instagram_reply_id가 없는 첫 시도 행도 `updated_at − 5분` 이후 계정주인 답변을 봇 게시로 인정한다. 클레임 직전 5분 창에 운영자가 인스타 앱에서 직접 답하면 실제 문구는 미발송인데 posted 마감 + 그 답글 id로 봇 행(author_kind=bot, text=미발송 문구)이 오기록된다. 공개 발송 사고는 없으나 기록 정합성 훼손. 완화: 시각 경로를 재시도(posting 이력) 행에만 적용하거나 grace 축소.
- **R-6. MINOR — W1 잔여 미시창** `deliver_reply_service.rb:181·208-210` — auth 실패 시 `resolve_connection`을 클라이언트 생성과 mark_broken!에서 두 번 읽는다. 그 사이 토큰 교체가 끼어들면 새(정상) 연결을 error로 마킹할 수 있다(ms급).

## 회귀

- 지정 세트 재실행(`RAILS_ENV=test tmp/rt.sh bin/rails test test/services/reply_deliveries test/services/reply_generations test/jobs/send_replies_job_test.rb test/jobs/generate_replies_job_test.rb test/models/instagram_reply_test.rb test/services/instagram/client_test.rb`): **130 runs, 417 assertions, 0 failures**. T-C·T-G(생성 32+재생성 7)·T-D 기존 단언 의미 유지 — 테스트 파일 무수정 확인.
- 1-hop 재확인: `CollectCommentsJob`(ran/skipped 체인 — R-1 트리거 근거)·`GenerateRepliesJob`(pending exists? 조건)·`ApproveReplyService`(승인 트리거 — 대량 승인 시 R-1 동일 적용)·`CreateManualReplyService`(무가드 생성 — B1 커버 확인). RPL-001 모드 스냅숏·승인 필터는 send_targets에 유지.

## 판정: CHANGES_REQUESTED

**BLOCKER 0.** 1차 지적 11건 중 B1·B2 주경로·C1·C2·W1·W2·M1·M3·M4 해소 확인. 잔여·신규 6건 — CRITICAL 1(R-1)·WARNING 3(R-2·R-3·R-4)·MINOR 2(R-5·R-6). R-1은 루프 안 remaining 재계산 한 절 수준의 최소 수정이 가능하고, R-2는 3-S 임대 CAS 과제로 이관 가능한 크기다. 수정 루프 상한(2회) 도달 상태이므로 오케스트레이터는 R-1의 즉시 수정 또는 명시적 수용(다운그레이드 근거 기록) 중 결정이 필요하다.

---

# 최종 재리뷰 (2026-12-12, 3회차 — 루프 2/2 완료, 배치 최종 판정)

대상: 6-3 수정 3건(R-1·R-3·R-5) + R-4 보강 테스트 12건 + 합의 이관 4건(W3·R-2·R-6·M2) 악화 여부. 기록 대조: `parallel/F6/06_fix.md` 6-3 절, `parallel/T-D/07_test_report.md` 보강 절.

## 6-3 수정 3건 판정

1. **R-1 — 해소(통과)** `app/jobs/send_replies_job.rb:26-30` — 루프 각 반복의 발송 직전 `ReplyDeliveries::HourlySentCountQuery` 재계산 + 0 이하 break. 논리 추적(매분 재트리거·백로그 40·상한 20): 모든 실행이 매 발송 전 공유 posted 카운트를 다시 읽으므로 카운트가 상한에 닿으면 뒤이은 체크가 전부 break — 재리뷰 R-1의 백로그 비례 합산 초과는 해소됐다. `send_targets` 인자(cap)는 목록 상한으로만 쓰여 중복 계산이 없다.
2. **R-3 — 해소(통과)** `app/services/reply_deliveries/deliver_reply_service.rb:92-97` — verify_target! rescue의 auth 경로가 handle_failure와 동일 결선(mark_failed!(auth) + `resolve_connection.mark_broken!` + `stopped`)이 됐다. 1-hop 확인: `InstagramConnection#mark_broken!` → `recompute_status!` → 봇 정지(app/models/instagram_connection.rb:37-40, ACC-005), 잡 루프는 `:stopped` 즉시 break(send_replies_job.rb:41). 배치 소진 없이 즉시 결선 — 재리뷰 지적(1주기 지연 자기 치유) 해소.
3. **R-5 — 해소(주 경로 통과)** — 시각 기반 감지가 `retry_attempt`에서만 켜지고(detect_posted_reply_id의 `next unless time_based`), 첫 시도는 `instagram_reply_id` 직접 일치만 인정 — 첫 시도 오인(미발송 문구의 봇 행 오기록) 닫힘. `confirm_posted!`는 `time_based: true` 고정으로 실시도 행 회수 경로 유지. executions 전달 1-hop: send_replies_job.rb:34 `retry_attempt: executions > 1` → deliver → 서비스(line 83) — 누락 없음.

## R-4 보강 테스트 12건 신뢰성

형식적 단언 없음 — 상태 전이·호출 시퀀스(`client.calls`)·WebMock 부정 단언으로 실동작을 고정한다. B1×4(가드 hold + create_reply 미호출·revise 거부 text 불변), R-3(stopped + connection error), R-5 쌍(같은 응답 데이터에서 플래그만 바꿔 target_gone/posted가 갈리는 것 단언 — 플래그 전파를 정확히 검증), B2(응답 블록에서 타 실행 점유를 주입해 CAS 실패→skip·GET/POST 0회 실증), C2(368 → stop!·잔여 pending 유지·무호출), M3(0 generated·AI 요청 0·skip_reason nil), M4(chat_json 시점 경합 행 주입으로 RecordNotUnique 무노출·경합 행 보존) — 우수.

약점 1건 — **WARNING(테스트 강도, 결함 아님)**: R-1 재계산 테스트(send_replies_job_test.rb:271)는 단일 실행·전 성공 시나리오라 시작 시 1회 계산인 구 구현과 결과가 동일해 구 구현에서도 통과한다 — 교차 실행 합산 초과를 변별하지 못한다. B2 테스트와 같은 응답 블록 부작용 주입(진행 중 다른 행을 posted로)이면 변별 가능. 구현 자체는 위 코드 추적으로 올바름 확인 — 4단계 테스트 보강 과제로 이관 권장.

## 잔여 지적 (WARNING 2 · 관찰 2)

- **R-7. WARNING — executions는 "행에 선행 시도 있음"의 불완전 프록시** `deliver_reply_service.rb:74` + `send_replies_job.rb:34·90`: 선행 실행이 남긴 posting 행(응답 미수신 → 5분 뒤 자기 재시도 대기)을 **다른 첫 실행(executions=1)**이 처리하면 retry_attempt=false라 시각 감지가 꺼여, 실제 게시된 봇 답변을 owner_replied?가 target_gone으로 마감할 수 있다(C1류 기록 불일치 + 수집이 그 답글을 owner 행으로 저장하는 LRN-002 우회 가능). 성립에 ①응답 유실 POST ②교차 실행 픽업 ③GET 가시의 3중 정렬이 필요한 희귀 경로고, 미가시 분기는 합의된 R-2(이중 POST)와 같은 교차 posting 처리 계열이라 R-2의 posting 임대 이관이 함께 흡수된다(임대가 있으면 그 행은 소유 재시도(executions=2, 감지 켬)만 처리). C1의 주 재시도 경로(자기 잡 executions=2)는 보호 유지. 임대 도입 시 행 기반 신호(로드 시점 posting 행 id 집합 전달 등)로 정확화 권장.
- **R-8. WARNING — R-1 테스트 변별력**(위 약점 1건과 동일 — 테스트 보강 과제).
- **관찰 A(등급 없음) — R-1 잔여 TOCTOU 미시창**: 체크→sleep(10~40초)→POST 순서라 경계 카운트(remaining 1)에서 겹치는 실행들이 같은 카운트를 보고 각 1건씩 보낼 수 있다. 초과분은 동시 실행 수(워커 3스레드)로 상한 — 시간당 ~1~3건 수준이고 백로그 비례 초과(수정 전)와는 본질적 차원이 다른 잔여. 재리뷰 R-1이 처방한 최소 수정의 귀결이므로 등급 없음. (posted만 카운트해 응답 미수신 temporary 행이 확인 전까지 누락되는 창도 같은 계열 — confirm_posted!의 posted_at 기록으로 회수.)
- **관찰 B(등급 없음)**: 잡→서비스 executions 배선(executions>1 → time_based)은 잡 레벨 테스트가 없고 코드 확인만이다 — 서비스 단위 쌍 테스트(R-5)가 실질 커버.

## 합의 이관 4건 악화 여부 — 전부 불변

- **W3**(F5 재스캔): 6-3은 F5 쿼리·생성 경로 미접촉. (R-1 재계산으로 발송 잡에 행당 COUNT 1회 추가 — cap 20행 이하로 무시 가능.)
- **R-2**(posting 임대 창): R-5로 창 크기 불변 — 이중 POST 분기(미가시)는 동일하고 가시 분기의 귀결만 posted→target_gone으로 바뀐 것(R-7이 이를 기록). 오히려 R-7이 임대 도입 근거를 보강.
- **R-6**(ms급 resolve_connection 창): R-3이 verify_target rescue에 같은 패턴의 resolve_connection 호출을 추가했으나 handle_failure와 동일 노출 수준 — 악화 없음.
- **M2**(PRD 용어): 코드 미접촉 — 불변.

## 검증

- 스코프 독립 재실행: `RAILS_ENV=test tmp/rt.sh bin/rails test test/services/reply_deliveries test/services/reply_generations test/queries/reply_deliveries test/jobs/send_replies_job_test.rb` — **93 runs, 345 assertions, 0 failures, 0 errors**(보강 12건 포함 현재 트리).
- 전체 게이트(515 runs 2,266 assertions 0 failures · rubocop 141 files 0 · zeitwerk OK · brakeman 0)는 오케스트레이터 7-S 재게이트 기록 신뢰.
- 외부 API 실호출 없음(PRD 12.6) — 발송 서비스 주입 가짜, 잡 WebMock 스텁만 사용.

## 판정: APPROVED

**BLOCKER 0 · CRITICAL 0.** 6-3 3건 모두 주 지적 해소(공개 발송 안전의 주 경로 — pending CAS 점유·발송 직전 가드·정지 즉시 결선·상한의 백로그 스케일 초과 제거 — 가 모두 닫혔다). 잔여 WARNING 2(R-7·R-8)는 R-2 posting 임대 이관 과제와 4단계 테스트 보강 과제로 흡수 가능한 크기이고 즉위 위험(공개 발송 사고·데이터 정합성 훼손)이 없다. 루프 상한(2회) 도달 — 본 판정이 배치 최종 판정이다.
