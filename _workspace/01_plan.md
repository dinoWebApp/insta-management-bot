# 01_plan.md — Batch C(3단계: F5 답글 생성 + F6 발송) 병렬 배치 플랜 (2026-12-12)

- 규모: Full · 병렬 배치 · 절약 모드. 승인: 2026-12-12(커밋 후 진행 + 플랜 승인). 베이스: main `3abeaed`(clean) · 백업 `tmp/backup/batch-c-pre-3p-20261212-165834.tgz`
- 파형: `2(문서) → 3-C1(기반·직렬) → 3-P(F5 생성 ∥ F6 발송) → 3-S(통합) → 7-P(테스트 3분할) → 7-S(게이트) → 4 → 5(리뷰) → 6? → 8(실행 검증) → 9`
- 화면 없음(승인·개입 UI는 4단계 F8이 서비스 진입점을 호출). 완료 기준의 "실제 1건 발송"은 운영자 몫(테스트 게시글 — 14장 #6 동시 확인).

## 태스크·소유권 표

| 태스크 | 소유 파일 | 금지 |
|:---|:---|:---|
| C1 기반 | `db/migrate/*`(instagram_replies 생성 + comments 건너뜁 열), `db/schema.rb`, `app/models/instagram_reply.rb`(신규), `app/models/instagram_comment.rb`(기록 메서드만), `app/services/instagram.rb`(오류 확장), `app/services/instagram/client.rb`(create_reply) | 잡·서비스·다른 모델·routes·recurring |
| F5 | `app/services/reply_generations.rb` + `/reply_generations/generate_reply_service.rb`, `app/queries/reply_generations/pending_targets_query.rb`, `app/jobs/generate_replies_job.rb` | 모델·C1 파일·F6 파일·공유 파일 |
| F6 | `app/services/reply_deliveries.rb` + `/reply_deliveries/{deliver_reply,approve_reply,reject_reply,revise_reply,create_manual_reply,delete_posted_reply}_service.rb`, `app/queries/reply_deliveries/hourly_sent_count_query.rb`, `app/jobs/send_replies_job.rb` | 모델·C1 파일·F5 파일·공유 파일 |
| 3-S | `app/jobs/collect_comments_job.rb`(생성 잡 큐잉 결선), `config/locales/ko.yml`(필요 시), 계약 불일치 정리, (routes·recurring.yml은 변경 없을 것 — 필요 시 여기서만) | 새 기능 |

## C1이 확정해 넘기는 계약 (F5·F6이 준수)

- `InstagramReply::STATUS = %w[pending posting posted failed hold rejected deleted]` · `FAILURE_KINDS = %w[target_gone account_restricted auth temporary unknown]`(PRD 10.1.1 분류 표)
- 스코프·전이: `.active`(pending/posting/posted) · `mark_posting!` · `mark_posted!(instagram_reply_id:, posted_at:)` · `mark_failed!(kind:, message:)` · `mark_hold!(reason:)` · `mark_rejected!(reason:)` · `mark_deleted!` · `revise_text!(text, at:)`(text_history push) · `approve!(at:)` — 시각 인자는 키워드 전용(2단계 교훈)
- `InstagramComment#record_generation_skip!(reason, at:)` — skip_reason·skip_at 기록(GEN-003·11.3)
- GEN-011: 부분 유니크 인덱스 `instagram_comment_id UNIQUE WHERE status IN ('pending','posting','posted')`
- `Instagram::Client#create_reply(comment_id:, message:)` — POST 본문 `{message}`, 응답 id 반환. 오류는 instagram.rb 계층으로(계정 제한·대상 없음·권한·일시·알 수 없음 — 10.1.1 표)

## 잡 체인 (3-S 결선)

수집 주기 성공 완료 + `BotSetting.enabled?` → `GenerateRepliesJob` → 생성 완료 + auto 모드 + pending 존재 → `SendRepliesJob` · `ApproveReplyService` → `SendRepliesJob`. 승인 모드 pending은 발송하지 않고 대기(RPL-001). 모드는 생성 시점 행에 기록(RPL-003).

## 주요 Rule ID

GEN-001~012 · RPL-001~014 · LRN-002(봇 답글 author_kind=bot 저장, 수집이 덮지 않음)·003·007 · SEC-004·005 · ACC-005 · COL-002 · 12.2·12.3 — PRD v0.8 행 범위: F5 L325~372·F6 L374~409(구현 방식 포함), 10.1.1·10.2·11.3, 19.5 L1205~1220·19.6 L1222~1239

## 위험·대응

- 발송 간격 sleep(10~40초)은 SendRepliesJob 내부 처리 — 이벤트 기반 짧은 잡으로 워커 점유 최소화
- 계정 제한 정지는 발송 도메인 전용 결선(`BotSetting.stop!`) — `mark_broken!` 경로와 분리(AGENTS.md)
- 생성 프롬프트 보류 판정 품질은 가짜 응답 경계 테스트로 구조만 검증 — 실제 품질은 4단계 승인 모드 운영에서 확인
- 외부 API 실호출 금지(PRD 12.6) — create_reply 포함 전부 가짜 응답. 14장 #6은 실등록 때 운영자 확인

## 테스트 계획 (7-P 3분할)

T-C: client create_reply·오류 분류·모델 상태 전이·부분 유니크 ∥ T-G: F5 대상 판정·프롬프트 구성(SEC-005·LRN-003·007)·가드·재생성·보류·기록 ∥ T-D: F6 간격·상한·직전 확인·재시도 전 게시 확인·계정 제한 정지·운영자 작업·author_kind=bot + 잡 체인 통합. 실행은 `tmp/rt.sh` 직렬화.
