# 03_implementation.md — Batch C 3-P 파형 F5 답글 생성 도메인 (2026-12-12)

## 변경 파일 (모두 신규, 화이트리스트 내)

- `app/services/reply_generations.rb` — 네임스페이스 + `Result`·`RegenerationResult` Struct
- `app/services/reply_generations/generate_reply_service.rb` — 생성 코어
- `app/services/reply_generations/regenerate_reply_service.rb` — 운영자 '다시 생성'
- `app/queries/reply_generations/pending_targets_query.rb` — DB 수준 대상 선정
- `app/jobs/generate_replies_job.rb` — 주기 트리거 잡

## 주요 상수 (GenerateReplyService)

- `MAX_TOKENS = 1000`(10.2) · `GUARD_RETRY_LIMIT = 1`(GEN-009) · `AI_RETRY_LIMIT = 1`(GEN-010)
- `EXAMPLE_COUNT`는 `ToneLearnings::REFERENCE_EXAMPLE_COUNT`(12, LRN-007), 본문 절단 `TEXT_LIMIT`(500) 재사용
- 가드: `URL_PATTERN`(http·https·www) → 길이(reply_max_length) → 최근 20건 posted 중복(GEN-008, 게시글 단위 최근순) → 빈 문장(문자·한글 제거 후 공백) → 사실 단정 `FACTUAL_PATTERNS`(휴리스틱 5종)
- reasoning_effort는 넘기지 않음 — `ZAi::Client` 기본 low(브리핑 지시)

## 프롬프트 (PRD 10.2)

- 시스템: 대리 답변 역할·말투 규칙·보류 기준 9종·지시 방어(GEN-005)·URL·사실단정 금지·JSON 스키마 `{reply}`/`{hold, reason}`
- 사용자 순서: 게시글 캡션(있으면) → 방문자 댓글 → 기존 대댓글 맥락(운영자/방문자 표시, 20건) → (재생성 시 가드 피드백) → 말투 가이드(LRN-003 프로필보다 앞) → 말투 프로필 → 예시 12쌍(LRN-007 최신순)
- 전 본문 `ToneLearnings.mask_mentions`(SEC-005) + 500자 절단

## 처리 흐름·재시도 경계

- 대상: `PendingTargetsQuery` — 최상위·visitor·collected_with_bot_on·skip_reason nil·숨김·삭제 제외·유효시간(GEN-002)·활성 답글 배제(GEN-011)·owner 대댓글 있는 댓글 배제(GEN-003). 차단 사용자/키워드는 서비스에서 Ruby 비교 후 `record_generation_skip!("blocked_user"/"blocked_keyword")`
- AI 오류: RateLimit·Transient·Response(응답 이상 포함) → 1회 재시도(GEN-010) 후 실패. Authentication·Balance·SensitiveContent·InvalidRequest → 즉시 실패(GEN-012)
- 실패·보류도 **행을 만들어** 기록한다 — 실패는 `mark_failed!(kind: "unknown", message: "생성 실패: <코드>")`, 보류는 `mark_hold!(reason)`. text NOT NULL이라 자리표시 문구 `"(생성 실패)"` 사용(실제 사유는 failure_message/hold_reason)
- 정상 문구: 첫 호출에서 pending 행 생성 → 가드 → 위반 시 같은 행 `revise_text!`(text_history, RPL-011)로 재생성 1회(GEN-009) → 재위반 시 `mark_hold!("가드: <사유>")`. 토큰 사용량은 재시도·재생성 분 누적
- `GenerateRepliesJob`: retry_on 없음, `BotSetting.current&.enabled?` 아니면 즉시 종료. `# 3-S: 자동 모드면 SendRepliesJob.perform_later` 자리 표시 주석만 둠

## 재사용·위임

- `RegenerateReplyService#call(reply:)` — pending·hold·failed·rejected만 허용. **pending(승인 대기)은 활성 답글이라 GEN-011 유니크 인덱스 충돌 → 새 행 생성 전 이전 행을 `mark_hold!("다시 생성으로 대체")`로 마감**(브리핑의 '그 상태로 남는다'와의 예외 — 데이터 무결성 우선, 리뷰 확인 포인트). 나머지 상태는 활성 답글 존재 시 실패 반환
- 단건 흐름은 `GenerateReplyService#generate_for_comment`를 재사용(공개 메서드)

## 자체 검증

- `bin/rubocop` 대상 5파일: 5 files, no offenses (0 에러)
- 전체 테스트·runner·zeitwerk·서버 기동은 병렬 규칙상 미실행(7-P Tester가 GEN 규칙별 테스트 작성)
- 코드 재독 확인: `comment.instagram_replies` 같은 없는 연관 사용 없음(InstagramComment#replies는 InstagramComment 대댓글), 키워드 전용 시각 인자 준수(`at: @now`), Job 인자 없음, 외부 호출은 `client.chat_json` 경유뿐

## 계약 편차 수정 (2026-12-12 2차 — 코드 대조 지적 반영)

**문제**: 1차 구현은 Query가 숨김·삭제·유효 시간·봇 꺼짐·계정주인 답변을 쿼리 필터로 조용히 제외해
8.5 표시 상태(4단계)가 근거로 쓸 skip_reason 기록이 남지 않았다(PRD F5 구현 방식·기능명세 편차).

**수정 내용**:
- `PendingTargetsQuery` — 필터를 `skip_reason: nil`(재평가 없음) + 활성 답글 없음(GEN-011)만 남기고
  평가 대상을 넓게 반환. `now:` 인자 제거(유효 시간 판정을 서비스로 이동), `setting:`만 받는다.
- `GenerateReplyService#skip_reason_for` — 순서대로 1사유 판정: 운영자 댓글 → 방문자 대댓글 →
  봇 꺼짐 기간(GEN-001) → 숨김·삭제 댓글(GEN-003) → 유효 시간 경과(GEN-002) → 차단 사용자 →
  차단 키워드 → 이미 답한 댓글(owner 대댓글 존재). 통과한 최상위 방문자 댓글만 생성 단계.
- `ReplyGenerations::SKIP_REASONS` — 8종 라벨 해시를 네임스페이스 파일에 상수화(4단계 화면·7-P 테스트 근거).
  `record_generation_skip!` 값은 라벨 문자열 그대로("blocked_user" 코드 폐지).
- `Result`에 `skip_counts`(사유 라벨별 건수) 추가. `generate_for_comment` 반환 규약 변경:
  `:generated/:held/:failed/사유 라벨 문자열` — `RegenerateReplyService`도 문자열 반환 시 실패 처리.
- **추가 가드**: 활성이 아닌 답글 행(보류·실패·거절·삭제 이력)이 이미 있는 댓글은 기록 없이
  조용히 건너뛴다(`:skipped`) — 자동 재생성 무한 루프 방지. 다시 생성은
  `RegenerateReplyService`(운영자 개입) 몫이며 기존 이력 행·skip 기록을 덮지 않는다.
- 성능 비고: 평가 대상이 넓어져 매 주기 이력 댓글까지 순회한다 — skip_reason 기록으로 1회만
  평가되고, owner 대댓글 존재 확인은 댓글당 1쿼리다(인덱스 parent_id·author_kind 존재).
  4단계에서 병목이 보이면 owner_reply 캐싱 검토.

검증: `bin/rubocop` 5파일 0 에러(2회). 전체 테스트·runner·zeitwerk는 병렬 규칙상 미실행.

## Phase 6 수정 (2026-12-12 — T-G 버그 2건)

1. **위치 인자 호출(ArgumentError)** — `revise_text!(outcome.text, @now)` → `revise_text!(outcome.text, at: @now)`.
   파일 전체 재점검: `mark_hold!`·`mark_failed!`·`record_generation_skip!` 호출은 모두 `at:` 키워드로
   이미 준수(2건 외 동일 유형 없음).
2. **재생성 경로 차단(RPL-011)** — `generate_for_comment`의 이력 행 가드를 `InstagramReply.active.exists?`로
   좁혀 RegenerateReplyService의 새 pending 행 생성을 열어줬다. 다만 T-G 테스트(PR 8.5·F5 기대값:
   "이력 행 있는 댓글은 자동 경로에서 기록 없이 건너뛴다")와 PRD(자동 재생성 금지 — 실패는 운영자가
   '다시 생성')가 이 좁힌 가드만으로는 충돌해, **가드를 이원화**했다:
   - `call`(자동 경로) 루프: 답글 행이 하나라도 있으면(비활성 이력 포함) 기록 없이 `:skipped` —
     재생성 무한 루프·중복 실패 행 방지(GEN-010)
   - `generate_for_comment`(Regenerate가 재사용): 활성 답글만 생략 — 새 pending 행 생성 허용(RPL-011)
   테스트 기대값은 PRD와 합치하므로 테스트는 수정하지 않았다.

검증: `bin/rubocop` 5파일 0 에러. `RAILS_ENV=test tmp/rt.sh bin/rails test test/queries/reply_generations
test/services/reply_generations test/jobs/generate_replies_job_test.rb` → **47 runs, 176 assertions,
0 failures, 0 errors, 0 skips**.

## 3-S에 넘길 결선 요청

1. `GenerateRepliesJob#perform` 말미의 `# 3-S` 주석 자리에 자동 모드 큐잉 추가: 생성 후 `setting.mode == "auto"` && pending 행 존재 → `SendRepliesJob.perform_later`(RPL-001 — approval 모드는 큐잉 금지)
2. `collect_comments_job.rb` 수집 주기 성공 완료 지점에서 `GenerateRepliesJob.perform_later` 큐잉(봇 켜짐은 잡이 자체 판정하므로 무조건 큐잉해도 무방)
3. 실패 행의 자리표시 문구 `"(생성 실패)"` — 4단계 댓글함 표시에서 failed 행은 failure_message 위주 표시 권장
4. ko.yml에는 새 속성 문구 불필요(화면 없음) — 보류·실패 사유는 행 값 그대로 표시
