# F3L 말투 학습 서비스·잡 구현 기록 (Batch B 병렬 3-P, 2026-12-11)

## 생성·수정 파일

- `app/services/tone_learnings.rb` — 수정: `FAILURE_MESSAGES` 상수 추가(기존 상수·`mask_mentions` 유지), 네임스페이스 주석 실제에 맞게 갱신
- `app/services/tone_learnings/build_examples_service.rb` — 신규: 수집 진입점 재사용 + 트랜잭션으로 예시 쌍 전면 재생성
- `app/services/tone_learnings/generate_profile_service.rb` — 신규: 최신 50쌍 입력 → Z.ai `chat_json` → 7항목 JSON 검증 → "항목명: 내용" 7줄 텍스트
- `app/jobs/learn_tone_job.rb` — 신규: 예시 생성 → 프로필 생성 순차 실행, 오류 분류·실패 기록, 재시도 상한

## 변경 요약

- BuildExamplesService: `CommentCollections::SyncRecentPostsService` 공개 진입점으로 최근 게시글(`LEARNING_POST_LIMIT` 30, LRN-009)을 새로고침 조회하고 `Paused`·`ConnectionBroken`은 전파. `post_ids`로 학습 범위 한정 후 `delete_all` → `insert_all!`을 한 트랜잭션으로 실행. 쌍 추출은 조인 1개 SQL — 대댓글 `author_kind='owner'`·삭제 아님·본문 있음(봇 `bot`·방문자 대댓글·삭제분 제외, LRN-001·002), 상위 댓글은 최상위(`parent_id IS NULL`)·`visitor`·삭제 아님·본문 있음. 계정주인 대댓글 1건 = 1쌍
- GenerateProfileService: 입력 블록 "댓글:/답글:" 두 줄, `mask_mentions` 거친 본문 앞 500자, 쌍 사이 빈 줄 — 작성자 아이디 미포함(SEC-005). 응답은 마크다운 펜스 제거 후 `JSON.parse`, Hash이고 `PROFILE_KEYS` 7개 값이 모두 공백 아닌 문자열이어야 성공, 아니면 `ZAi::ResponseError`(프로필 미성공 시 이전 프로필 유지 — LRN-008). `SYSTEM_PROMPT`은 명세 원문 그대로. 요청·응답 본문·키를 로그에 남기지 않음(SEC-004)
- LearnToneJob: 중복 실행 가드(`executions < 2 && running? && !stale?`) → `start_learning!` → 연결 없으면 `unconnected` 실패 → 예시 생성 뒤 `learning_post_count` 저장(프로필 실패와 무관하게 범위 남김, LRN-008) → 쌍 0이면 AI 호출 없이 `no_examples` 실패(LRN-004) → 프로필 성공 시에만 `tone_profile` 덮어쓰고 `finish_learning!`. `retry_on`(RateLimit·ZAi/Instagram Transient, 30초·attempts: 2) 콜백에서 `fail_learning` — 재시도 대상은 rescue하지 않아 retry_on으로 간다. 분류 밖 `StandardError`는 `Rails.error.report` 뒤 실패로 마감. `failure_code`는 자식 클래스 먼저, 부모(`ZAi::Error`→`ai_response`, `Instagram::Error`→`instagram_error`)는 뒤에 둠

## 적용 Rule ID

LRN-001 · LRN-002 · LRN-004 · LRN-006 · LRN-008 · LRN-009 · SEC-004 · SEC-005 · SEC-006 · GEN-010 · GEN-012

## 자체 체크리스트

- [x] 외부 API 호출은 Service(`ZAi::Client`·`Instagram::Client` 주입)·Job 경유만, 클라이언트 자체 재시도 없음
- [x] 재시도 상한 — 30초 뒤 1회(attempts: 2), 무한 재시도 없음
- [x] Service는 `params`·`request`·`Current` 미사용, 진입점 `#call`, 모델에 쓰기 메서드 추가 없음(`insert_all!`·`delete_all` 사용)
- [x] LRN-002 — 봇 답글은 `author_kind = 'bot'` 행 기준 제외(운영자 본문 수정과 무관)
- [x] LRN-008 — 프로필은 성공했을 때만 덮어쓰고, 실패 시 학습 예시·범위는 갱신 유지
- [x] SEC-004 — 로그·메시지에 API 키·요청/응답 본문 미노출
- [x] SEC-005 — 입력에 작성자 아이디 없음, `@멘션`은 `mask_mentions` 경유
- [x] frozen_string_literal, 스페이스 2칸, 한국어 주석+Rule ID, 상수 `freeze`
- [x] Job 인자 없음(스칼라만 원칙 준수), 멱등 가드 존재

## 검증 결과

- `bin/rubocop app/services/tone_learnings.rb app/services/tone_learnings/ app/jobs/learn_tone_job.rb`: 4 files inspected, no offenses
- 브리핑에 따라 `bin/rails test`·`zeitwerk:check`·runner·콘솔·서버 기동 미실행(형제 반쪽 파일·테스트 DB 공유) — 통합 뒤 오케스트레이터가 전체 검증

## 미해결 사항·판단 근거

- 쌍 추출 SQL은 조인 별칭 `parent_comments`를 명시적으로 둠 — `where(parent: {...})` 해시 조건도 가능하나 select 별칭과 통일해 의도를 명확히 함
- `GenerateProfileService#call`에서 예시가 0쌍이면 ResponseError를 던지도록 가드를 뒀다 — 잡이 LRN-004로 먼저 끊지만 서비스 단독 호출 시 AI 호출 없이 실패하도록 방어
- 프로필 입력 마지막 블록 뒤에 heredoc 개행이 1개 남는다(쌍 사이는 정확히 빈 줄 1개) — API 동작에 무해
- `InstagramConnection.current`·`CollectionState.current` 존재 확인(각 모델 `self.current`). 테스트는 7-P 테스터 전담 — 이 파형에서 미작성
