# 03_implementation.md — Batch B 기반 파형 F1 (2026-12-11)

## 생성/수정 파일
- 마이그레이션 5개(신규): `db/migrate/20261211051716_create_instagram_posts.rb` · `20261211051717_create_instagram_comments.rb` · `20261211051718_create_collection_states.rb` · `20261211051719_create_tone_examples.rb` · `20261211051720_add_learning_columns_to_bot_settings.rb` (+ `db/schema.rb` 자동 갱신)
- 모델 신규: `app/models/instagram_post.rb` · `instagram_comment.rb` · `collection_state.rb` · `tone_example.rb`
- 모델 수정: `app/models/bot_setting.rb` (학습 상태 상수·검증·메서드만 추가)
- 네임스페이스 신규: `app/services/comment_collections.rb` (오류 2개: Paused·ConnectionBroken) · `app/services/tone_learnings.rb` (상수 + `mask_mentions`)
- Query 신규: `app/queries/comment_collections/status_query.rb` · `app/queries/tone_learnings/summary_query.rb`

## 변경 요약
- 마이그레이션: 표·열 추가 전용(drop·remove 없음) — 개발 DB 기존 행 보존 확인. 명세대로 열·인덱스 구성(posts: media_id unique + [account_id, posted_at], comments: comment_id unique + author_kind + 자기 참조 FK, collection_states: singleton_key unique, tone_examples: source_comment unique FK)
- 모델: 명세 상수·scope·메서드 그대로 구현. `CollectionState.current`는 `BotSetting.current`와 같은 RecordNotUnique 재조회 패턴. `record_failure!`는 상한 도달 시 `pause_for_failures!` + true 반환
- 모델은 서비스 네임스페이스 상수를 참조하지 않음(Model → Service 금지). Query는 ToneLearnings 상수 참조(허용)
- 적용 Rule ID: COL-002·004·005·007·008·009, LRN-004·007·009, SEC-004·005, ACC-005·006, RPL-010

## 자체 체크리스트
- [x] 마이그레이션 추가 전용 — 개발 DB 보호
- [x] COL-002(comment_id unique)·COL-004(pause)·COL-009(연속 3회 실패 멈춤) 반영
- [x] LRN-004(MIN_EXAMPLES=10)·LRN-007(REFERENCE=12)·LRN-009(LIMIT=30) 상수
- [x] SEC-005 `mask_mentions` — AI 전송 시 @멘션 → @아이디
- [x] 상태 판정: CollectionState#status(idle/stopped/delayed/ok), StatusQuery(연결 error → stopped + connection_error)
- [x] 들여쓰기 2칸·frozen_string_literal·한국어 주석(Rule ID)

## 검증 결과
- `bin/rails db:migrate` 통과(5개, 추가 전용)
- `bin/rubocop`: 82 files, no offenses
- `bin/rails zeitwerk:check`: All is good (명시적 네임스페이스 + app/queries 조합 문제 없음)
- `bin/rails test`: 194 runs, 917 assertions, 0 failures, 0 errors, 0 skips

## 미해결 사항
- 없음. 뒤 파형 F2가 `comment_collections.rb`에 상수·서비스를, F3L이 `tone_learnings.rb`에 서비스를 추가할 예정
