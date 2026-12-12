# 07_test_report.md — Batch C 7-P T-G 답글 생성 도메인 테스트 (2026-12-12)

## 생성 파일 (화이트리스트 4개)

- `test/queries/reply_generations/pending_targets_query_test.rb` — 5 테스트
- `test/services/reply_generations/generate_reply_service_test.rb` — 27 테스트
- `test/services/reply_generations/regenerate_reply_service_test.rb` — 7 테스트
- `test/jobs/generate_replies_job_test.rb` — 3 테스트

합계 42 테스트(파일당 전체 실행 시 47 runs — 다른 파일과 합쳐 집계). 외부 API 실호출 0건 — Z.ai는 테스트 파일 안에 정의한 `ScriptedZAiClient`(응답 큐형 가짜, `enqueue_content`/`enqueue_error` 순서대로 응답)를 `client:` 주입으로 대체.

## 테스트 목록 (명 · Rule ID)

### PendingTargetsQuery (쿼리 — 좁히는 조건 2개만)
- skip 기록 없는 최상위 방문자 댓글만 반환 · GEN-003
- 활성 답글(pending) 있으면 대상 제외 · GEN-011
- 이력 행(hold·failed·rejected·deleted)은 대상에서 빼지 않음(넓은 대상) · F5
- commented_at 최신순 반환 · F5
- skip 기록 있으면 재평가 대상 아님(1회 평가) · GEN-003

### GenerateReplyService
대상 판정 체인: 운영자 댓글/방문자 대댓글/봇 꺼짐(GEN-001)/숨김·삭제(GEN-003)/유효 시간 경계 포함·제외(GEN-002)/차단 사용자·키워드(@·대소문자 정규화)/이미 답한 댓글 — 모두 SKIP_REASONS 라벨 일치 + AI 호출 0건 단언 / 정상 대상 생성 / 답글 이력 행 있으면 기록 없이 조용히 건너뜀(재생성 루프 방지)
프롬프트: 가이드 섹션이 프로필보다 앞(LRN-003) / 가이드·프로필이 시스템 프롬프트에 섞이지 않음+JSON 스키마(LRN-003·10.2) / 참조 예시 최신 12쌍만(LRN-007) / @멘션→@아이디·방문자 아이디 미포함(SEC-005) / 댓글 속 지시문 미채택·시스템 프롬프트 상수 유지(GEN-005) / 캡션 없으면 섹션 생략 / 전 본문 500자 절단
생성·가드: pending 행에 모드·모델·generation_count 기록(RPL-003) / URL 1회 재생성→재위반 보류+text_history(GEN-006·009·RPL-011) / 길이 초과 보류(GEN-007) / 최근 posted 동일 문장 보류(GEN-008·009) / 21건 중 최근 20건만 판정 경계(GEN-008) / 빈 문장·이모지 보류
보류·실패: hold 응답 보류+사유(GEN-004) / 사유 없는 hold→재시도(GEN-010) / 일시 오류 1회 재시도 후 성공(GEN-010) / 재시도 후 실패→failed 행(unknown·메시지·자리표시 문구)(GEN-010) / 인증 등 비재시도 즉시 실패·호출 1회(GEN-012) / 잔액·민감·잘못된 요청 3종(GEN-012) / 토큰 사용량 기록(10.2) / 모델·max_tokens 1000(10.2) / 유형별 Result 건수·skip_counts

### RegenerateReplyService
- hold→새 pending 행·이전 행 hold 유지(RPL-011) / failed·rejected 재생성(RPL-011) / pending 재생성 시 이전 행 "다시 생성으로 대체" 보류 마감(GEN-011 예외) / 활성 답글 충돌 시 실패·새 행 없음(GEN-011) / posted 재생성 불가 / 건너뜁 사유(이미 답함) 시 실패 / 재생성 AI 실패 시 실패 반환+failed 행(GEN-010·012)

### GenerateRepliesJob
- 봇 꺼짐 → 서비스 호출·큐잉 0(GEN-001) / 켜짐 → 서비스 실행 / approval 모드 + pending 존재 → SendRepliesJob 큐잉 금지(RPL-001; auto 큐잉은 3-S 결선)

## 실행 결과

- 명령: `RAILS_ENV=test tmp/rt.sh bin/rails test test/queries/reply_generations test/services/reply_generations test/jobs/generate_replies_job_test.rb`
- **47 runs, 146 assertions, 4 failures, 5 errors** — 실패 9건 전부 아래 코드 버그 2종이 원인(테스트 오류 아님, 재현 케이스 포함). 나머지 38건 통과.
- RuboCop 대상 4파일: no offenses(0 에러)

## 코드 버그 (Developer 전달 — 재현 케이스 포함)

### 버그 1 — `GenerateReplyService#ensure_reply_row`의 `revise_text!` 호출 인자 오류(5 errors)
- 위치: `app/services/reply_generations/generate_reply_service.rb:198` — `reply.revise_text!(outcome.text, @now)`
- 원인: `InstagramReply#revise_text!(text, at: Time.current)`는 키워드 전용 `at:`인데 위치 인자로 호출 → 가드 재생성(GEN-009)이 발생하는 순간마다 `ArgumentError: wrong number of arguments (given 2, expected 1)`.
- 재현: 정상 댓글 1개 + 가드 위반 응답(URL 포함 등)을 가짜 클라이언트로 1회 호출 → 재생성 단계에서 즉시 ArgumentError. `test/services/reply_generations/generate_reply_service_test.rb`의 "URL 포함 답글은 1회 재생성…" 등 5 테스트가 이 스택으로 실패.
- 수정 제안: `reply.revise_text!(outcome.text, at: @now)` (AGENTS.md 키워드 전용 인자 교훈 사례와 동일 유형).

### 버그 2 — RegenerateReplyService가 새 답글 행을 절대 만들지 못함(4 failures)
- 위치: `app/services/reply_generations/generate_reply_service.rb:69` — `return :skipped if InstagramReply.exists?(instagram_comment_id: comment.id)`가 RegenerateReplyService 경로에서도 동작함.
- 재현(정상 응답 주입): hold 상태 답글 1건 준비 → `RegenerateReplyService.call(reply:)` → 내부 `generate_for_comment`가 기존 행 존재만 보고 `:skipped` 반환 → `success: true`지만 새 행 없이 기존 hold 행이 `result.reply`로 돌아온다. pending 대상도 같음(마감 후 `:skipped`). failed·rejected도 새 pending 행 없음.
- PRD 위반: F5 "다시 생성은 새 답글 행을 만든다(이전 행은 이력 유지)" — RPL-011·GEN-011 설계와 불일치. RegenerateReplyService는 `generate_for_comment`를 재사용하면서 이 검사를 우회할 방법이 없다.
- 수정 제안(예시): `generate_for_comment`에 `allow_existing_reply:` 같은 재사용 옵션을 두거나, 단건 재생성용 분기(행 존재 검사를 자동 주기 경로에만 적용)로 분리. 어떤 쪽이든 계약은 테스트 기대(새 pending 행 + 이전 행 상태 유지)로 검증돼 있다.

## 가짜 클래스 설계 요약

- `ScriptedZAiClient`(generate_reply_service_test.rb 내 정의, RegenerateReplyServiceTest가 재사용): `chat_json(model:, system:, user:, max_tokens:)` 요청을 기록하고 응답 큐에서 `ZAi::Result(content:, usage:)` 또는 `ZAi::*Error`를 순서대로 반환/raise. 응답 큐가 비면 `ZAi::ResponseError` — 큐 누수를 즉시 드러낸다.
- Job 테스트: minitest/mock 부재에 맞춰 서비스 싱글턴 `new`를 임시 교체하는 `with_fake_service` 헬퍼 + `RecordingService` Struct(호출 기록).

## 주의 사항

- 테스트 DB 잔여 행 FK 오류 없음(댓글·답글 빈 픽스처 관례로 정리됨).
- 버그 1·2 수정 후 동일 명령 재실행 필요 — 수정되면 47 runs 전부 통과가 기대값이다.
- auto 모드 큐잉 단언(RPL-002)은 3-S 결선 후 추가 예정(브리핑 지시로 잡 단위 단언에서 제외).
