# F4C 구현 기록 — 댓글 수집 주기 서비스·잡 (Batch B 3-P, 2026-12-11)

## 생성 파일
- `app/services/comment_collections/run_cycle_service.rb` (신규)
- `app/jobs/collect_comments_job.rb` (신규)

## 변경 요약
- `CommentCollections::RunCycleService` — 주기 1회: 시작 가드(①연결 없음 ②연결 오류 ACC-005 ③멈춤 COL-004(복구 시각 경과 시 `clear_pause!` 후 진행) ④주기 미도달 ⑤잠금 실패) → `record_attempt!` → `SyncPostsService`(COL-003, `posted_since: now - target_post_days`) → `record_api_usage!` → 대상 선정·스캔(`scan_retryable?` COL-008, `change_scan_due?`/`refresh_due?` COL-007, 남은 페이지 상한 COL-006) → `record_success!`. `Paused`→`"paused"/"rate_limited"`, `ConnectionBroken`→`"broken"/"connection_error"`, `Instagram::Error`→`fail_cycle`(COL-009, `record_failure!` true면 `failure_pause: true`), 분류 밖 `StandardError`는 `Rails.error.report` 뒤 코드 `"error"`로 실패 기록. 잠금은 `ensure`에서 놓아준다(얻은 경우만).
- `CollectCommentsJob` — `retry_on` 없음(재시도 금지, PRD 10.3). 인자 없음(멱등). `failed && failure_pause`일 때 `CheckInstagramConnectionJob.perform_later`(COL-009).

## 적용 Rule ID
COL-001 · COL-003 · COL-004 · COL-006 · COL-007 · COL-008 · COL-009 · ACC-005 · SEC-004(호출·로그에 토큰 없음) · SEC-006(기존 클라이언트만 사용)

## 자체 체크리스트
- [x] 시작 가드에서 봇 켜짐을 보지 않는다(COL-001) — `bot_on?`은 ScanPostService의 `bot_on:` 기록용으로만 사용
- [x] 모델 메서드 시각을 키워드 인자로 전달(`paused?(at:)`·`due?(at:)`·`acquire_lock!(at:)` 등)
- [x] 서비스 안에서 `Time.current` 직접 호출 없음 — 주입된 `now`만 사용(`record_api_usage!` 내부는 연결 모델 소유)
- [x] 외부 API 호출은 기존 Service·Client 경유만, 재시도 상한 준수(잡 재시도 없음)
- [x] Paused·ConnectionBroken은 서비스에서 잡아내 Result로 변환 — 멈춤·연결 기록은 하위 서비스가 이미 수행
- [x] 형제 파일·공유 파일 수정 없음(화이트리스트 준수)

## 검증 결과
- `bin/rubocop` 대상 2파일: 2 offenses 0 (통과)
- 테스트·zeitwerk: 브리핑 지시로 미실행(통합 뒤 오케스트레이터가 전체 검증)

## 미해결 사항
- 없음. 판단 사유: 시작 가드 ③은 `paused?`가 "복구 시각이 미래"만 true이므로, false인데 `paused_until`이 남아 있으면(시각 경과) `clear_pause!`로 해제하고 진행하도록 구현했다(명세 취지와 동일).
