# 01_plan.md — 2단계(Batch B, 2026-12-11): 말투 학습(F3) + 댓글 수집(F4) — 병렬 배치

- 요청: 2단계 구현 — 말투 학습(F3)과 댓글 수집(F4). 문서 단계에서 AGENTS.md를 200줄 이내로 정리하는 것도 포함
- 1차 플랜(직렬)에 사용자 수정 요청: **병렬 배치로 진행** → 병렬 배치 파이프라인으로 재구성(2026-12-11)
- 모드: 절약(developer-lite·reviewer-lite·tester-lite) · 규모: **Full** · 파이프라인: **parallel**(동시성 상한 3)
- Git: `main`에서 작업(트리 깨끗함). 새 기능은 브랜치 권장 — 커밋 요청 시 브랜치를 만들어 진행한다

## 병렬 파이프라인 구조

```
2(문서) → 3-F1(기반·직렬) → 3-F2(조회 코어·직렬) → [백업] → 3-P(F4C ∥ F3L ∥ UI) → 3-S(통합)
       → 7-P(T-C ∥ T-L ∥ T-INT) → 7-S(배치 테스트 게이트) → 4 → 5 → 6? → 7? → 8 → 9
```

- 테스트(7)를 리뷰(5) 앞에 둔다 — 통합에서 '연결 직후 학습 잡'을 결선하면 기존 테스트가 깨질 수 있어, 리뷰가 실제 동작을 검증하게 한다(Batch R·V와 같은 순서, 이번 배치 한정)
- 기반 2파형을 직렬로 먼저 끝내는 이유: 두 기능이 같은 표·조회 코어를 쓰고, 마이그레이션 체인은 한 번만 생성해야 한다(Batch A '기반 → 통합 → 병렬'과 같은 방식)

## Phase 1-P — 병렬 안전 판정 3조건

| 태스크 | ① 파일 소유권 분리 | ② 의존 없음 | ③ 공유 파일 비수정 | 분류 |
|:---|:---|:---|:---|:---|
| F1 기반(스키마·모델·Query) | — | — | 마이그레이션·`db/schema.rb`를 만든다 | **직렬(기반)** — fan-out 전 단 1회 |
| F2 조회 코어(스캐너·동기화) | — | F1 산출물 | — | **직렬(기반)** — 3-P가 함께 쓰는 공용품 |
| F4C 수집 주기 | ✓ 자기 2파일 | ✓ F1·F2 산출물만 | ✓ | **병렬** |
| F3L 말투 학습 | ✓ 자기 4파일 + `tone_learnings.rb` 상수 | ✓ F1·F2 산출물만 | ✓ | **병렬** |
| UI 화면 2구역 | ✓ 자기 5파일 | ✓ F1의 Query만 | ✓ | **병렬** |
| S 통합(결선·공유 테스트 인프라) | — | 3-P 전 완료 | `routes.rb`·`recurring.yml`·`verify_connection_job.rb`·연결 컨트롤러·`show.html.erb`를 바꾼다 | **직렬(통합)** |

- 처음 설계에서는 F3가 F4의 조회 로직을 참조해 ②가 미충족이었다 → 조회 코어(스캐너·동기화)를 기반 파형으로 올려 두 기능이 '이미 완료된 선행 산출물'만 쓰게 했다(§6.14 3조건 통과)
- AGENTS.md의 '병렬 배치 후보 조합' 힌트를 이 구조로 갱신한다

## 파일 소유권 표

| 태스크 | 소유 파일(화이트리스트) |
|:---|:---|
| F1 | `db/migrate/*`(5개), `db/schema.rb`, `app/models/instagram_post.rb`, `instagram_comment.rb`, `collection_state.rb`, `tone_example.rb`, `bot_setting.rb`(수정), `app/services/comment_collections.rb`, `app/services/tone_learnings.rb`, `app/queries/comment_collections/status_query.rb`, `app/queries/tone_learnings/summary_query.rb` |
| F2 | `app/services/comment_collections.rb`(상수·오류 대응 추가), `app/services/comment_collections/sync_posts_service.rb`, `scan_post_service.rb`, `sync_recent_posts_service.rb` |
| F4C | `app/services/comment_collections/run_cycle_service.rb`, `app/jobs/collect_comments_job.rb` |
| F3L | `app/services/tone_learnings/build_examples_service.rb`, `generate_profile_service.rb`, `app/jobs/learn_tone_job.rb`, `app/services/tone_learnings.rb`(상수 추가) |
| UI | `app/controllers/tone_learnings_controller.rb`, `app/views/tone_learnings/_card.html.erb`(+ `_reference_examples.html.erb`), `app/views/comment_collections/_status_card.html.erb`, `app/helpers/tone_learnings_helper.rb`, `app/helpers/comment_collections_helper.rb` |
| S | `config/routes.rb`, `config/recurring.yml`, `app/jobs/verify_connection_job.rb`, `app/controllers/instagram_connections_controller.rb`, `app/views/instagram_connections/show.html.erb`, `test/fixtures/{instagram_posts,instagram_comments,collection_states,tone_examples}.yml`, `test/support/collection_test_data.rb` |
| T-C | `test/models/{instagram_post,instagram_comment,collection_state}_test.rb`, `test/services/comment_collections/*_test.rb`, `test/jobs/collect_comments_job_test.rb`, `test/queries/comment_collections/status_query_test.rb` |
| T-L | `test/models/{tone_example,bot_setting}_test.rb`, `test/services/tone_learnings/*_test.rb`, `test/jobs/learn_tone_job_test.rb`, `test/queries/tone_learnings/summary_query_test.rb` |
| T-INT | `test/controllers/tone_learnings_controller_test.rb`, 기존 `test/controllers/instagram_connections_controller_test.rb`, `test/jobs/verify_connection_job_test.rb`, `test/services/instagram_connections/*_test.rb`, `test/integration/*`(깨지는 기존 테스트 보정) |

## 문서로 확인한 외부 사양 (2026-12-11, Meta 공식 문서 — 실호출 없음)

- IG Media `comments_count`: "Count of comments on the media … **Includes replies on comments**" → 게시글 목록 1회 호출로 모든 게시글의 댓글 수 변동(새 댓글·새 대댓글)을 알 수 있다
- `GET /{게시글ID}/comments`: 최신순(기본), 조회 1회 최대 50건, 시각 조건 불가, 최상위 댓글만(`replies` 확장으로 대댓글 포함)
- `media_product_type`: `AD`·`FEED`·`STORY`·`REELS` → `STORY`는 수집에서 제외(스토리)
- 미확인(14장에 기록, 운영자 실계정으로 확인): `replies{…}` 묶음의 최대 건수·잘림 여부, 댓글 최신순 정렬이 엄격한지, 숨긴 댓글이 조회되는지, `comments_count`가 숨김 때 바뀌는지

## 설계 요약 (PRD v0.5에 구현 계약으로 기록)

### 저장 구조 — 신규 4표 + `bot_settings` 열 추가 (11.1)

| 표 | 행 | 주요 열 | 목적 |
|:---|:---|:---|:---|
| `instagram_posts` | 게시글 1행 | `instagram_account_id` · `instagram_media_id`(unique) · `media_type` · `media_product_type` · `permalink` · `caption` · `posted_at` · `comments_count` · `scanned_at` · `scan_started_at` · `scan_cursor` · `scan_error_code` · `scan_failed_at` | 수집 대상 게시글과 조회 진행 상태 |
| `instagram_comments` | 댓글·대댓글 1행 | `instagram_post_id`(FK) · `parent_id`(자기 참조 FK, 대댓글만) · `instagram_comment_id`(unique) · `username` · `text` · `commented_at` · `like_count` · `hidden` · `deleted_on_instagram` · `author_kind`(visitor/owner/bot) · `collected_with_bot_on` · `last_seen_at` | 수집한 댓글(COL-002) |
| `collection_states` | 1행 | `last_attempt_at` · `last_success_at` · `locked_at` · `paused_until` · `pause_reason`(rate_limited/connection_error) · `pause_message` · `consecutive_failures` · `last_error_code` · `last_error_message` | 수집 상태(8.3) 판정 재료 |
| `tone_examples` | 학습 예시 쌍 1행 | `source_comment_id`(FK, unique) · `comment_text` · `reply_text` · `replied_at` | "방문자 댓글 → 계정주인 대댓글" 쌍 |
| `bot_settings` 추가 열 | — | `learning_state`(running/succeeded/NULL) · `learning_started_at` · `learning_error_code` · `learning_error_message` · `learning_post_count` | 학습 실행 상태·수집 범위 (기존 `tone_profile`·`learned_at` 사용) |

- 작성자 구분: `username`이 연결된 계정과 같으면 `owner`, 아니면 `visitor`. 한 번 `bot`으로 표시된 행은 되돌리지 않는다(수집 upsert가 `author_kind`·`collected_with_bot_on`·`created_at`를 덮지 않는다 — LRN-002)
- 연결을 해제·교체해도 게시글·댓글·예시는 보존한다(ACC-006). 게시글은 연결 행이 아니라 `instagram_account_id`로 범위를 정한다
- `collected_with_bot_on`: 처음 수집할 때 봇이 켜져 있었는지(3단계 GEN-001 '봇 꺼짐 기간' 판정 기준 — 나중에 채울 수 없어 지금 기록)

### F4 댓글 수집 — `CollectCommentsJob` (운영 주기: 매분 틱, 설정 주기는 잡 안에서 판정)

1. **시작 가드**: 연결 없음 → 종료. 연결 상태 `error` → API 호출 없이 종료(ACC-005). `paused_until`이 미래 → 종료(COL-004). 직전 시작에서 주기(−5초 여유)가 지나지 않음 → 종료. 다른 주기가 실행 중(`locked_at` 3분 이내) → 종료. 봇 켜짐은 보지 않는다(COL-001)
2. **게시글 목록 동기화**(1~3페이지, 100건/페이지): `since` = 대상 기간 시작 − 1일(경계 여유), 앱에서 `posted_at ≥ 대상 기간 시작`으로 정확히 자른다(COL-003). `STORY` 제외. 저장은 upsert
3. **조회 대상 선정**(새 게시글부터): ① 댓글 수가 저장값과 다른 게시글 ② 한 번도 조회하지 않은 게시글 ③ 마지막 새로고침이 1시간 전을 넘은 게시글 ④ 이어 보기 커서가 남은 게시글. 주기당 댓글 조회 합계 50페이지 상한 — 남은 것은 다음 주기로(COL-006)
4. **게시글별 조회**(`ScanPostService`) — 2가지 방식
   - **변경 조회**(①): 최신순 첫 페이지부터. 방금 저장한 페이지에 새 댓글이 1건도 없으면 멈춘다(이미 아는 댓글만). 끝을 보거나 멈춘다 → `comments_count`를 API 값으로 맞춘다
   - **새로고침 조회**(②③④): 커서가 있으면 이어서, 없으면 처음부터. 페이지 끝에 닿으면 완료 — 마지막 새로고침 이후 보지 못한 댓글을 `deleted_on_instagram`로 표시. 5페이지가 남긴 채 끝나면 커서를 저장해 다음 주기에 이어 간다. 여러 주기에 걸쳐 마치면 `comments_count`를 비워 다음 주기에 변경 조회가 1회 일어나게 한다
   - 게시글당 5페이지 상한(COL-006). 대댓글 묶음에 다음 페이지가 있으면 `GET /{댓글ID}/replies`로 이어서 본다
   - `paging.next` URL에는 토큰이 들어 있다 — URL을 호출·저장·로그하지 않고 커서 값만 쓴다(SEC-004)
5. **오류 대응** (10.1.1 분류)

   | 오류 | 범위 | 대응 |
   |:---|:---|:---|
   | 호출 한도 초과(4·17·32·613·80002) | 주기 전체 | 즉시 멈추고 `paused_until` = 지금 + 복구까지 남은 분(없으면 15분). 시각이 지나면 자동 재개(COL-004) |
   | 토큰 무효·권한 부족·계정 유형·계정 제한 | 주기 전체 | `connection.mark_broken!`(봇 자동 정지, ACC-005·RPL-010). 주기 시작 뒤 토큰이 교체됐으면 기록하지 않는다 |
   | 일시·미분류 오류 — 게시글 목록 호출 | 주기 | 실패 1회로 세고 끝낸다. 3회 연속이면 15분 정지 + 연결 확인 잡 요청(COL-009) |
   | 일시·미분류 오류 — 게시글 하나 | 그 게시글만 | 그 게시글을 건너뛰고 나머지는 계속(COL-008). 일시 오류는 다음 주기, 그 외는 1시간 뒤 다시 시도 |

   주기 잡은 재시도하지 않는다 — 다음 주기가 다시 시도한다(상한: 정지·백오프)
6. **상태 기록**: 주기가 끝나면 `last_success_at` 갱신, 실패 수 0. 호출 한도 사용 비율은 연결에 기록
7. **수집 상태(8.3) 판정**: 연결 없음 → `idle` / 정지 중 또는 연결 `error` → `stopped` / 마지막 성공이 주기의 3배를 넘음 → `delayed` / 그 외 `ok`

### F3 말투 학습 — `LearnToneJob`

1. **실행 시점**(LRN-006): 연결 검사 통과 직후(`VerifyConnectionJob`), 주 1회(월요일 04시 서울, 운영 주기), '다시 학습' 버튼
2. **학습 예시 만들기**(`ToneLearnings::BuildExamplesService`): 연결된 계정의 최근 게시글 30개(LRN-009)를 수집 도메인의 공개 진입점(`CommentCollections::SyncRecentPostsService`)으로 동기화 → DB에서 쌍 추출: 최상위 방문자 댓글(`author_kind=visitor`)에 달린 계정주인 대댓글(`author_kind=owner`) 1건 = 1쌍. 봇 답글·방문자 대댓글은 제외(LRN-001·002) → `tone_examples` 전체를 새로 만든다(트랜잭션)
3. **말투 프로필 생성**(`ToneLearnings::GenerateProfileService`): 최신 50쌍을 Z.ai(JSON 모드, 설정 모델, `max_tokens` 4000)에 보내 7항목 JSON을 받는다. 본문의 `@아이디` 멘션은 `@아이디`로 바꿔 보내고 작성자 아이디는 보내지 않는다(SEC-005). 응답은 파싱·검증해 7줄 텍스트로 `bot_settings.tone_profile`에 저장, `learned_at` 갱신
4. **실패 처리**: 재시도 대상(Z.ai 한도·일시, Instagram 일시)만 30초 뒤 1회(GEN-010·GEN-012 기준). 그래도 실패하거나 재시도 금지 오류(키 없음·인증·잔액·민감·잘못된 요청·응답 형식)면 `learning_state=failed` + 사유·해결 방법. 예시는 갱신분 유지, 이전 프로필은 유지(LRN-008). 쌍이 0이면 AI를 부르지 않고 안내(LRN-004)
5. **중단 안전**: `running`이 10분을 넘으면 중단된 것으로 표시. 다음 학습이 덮어쓴다
6. **참조 예시**(LRN-007): `ToneExample.latest.limit(12)` — 3단계(F5) 지시문 조립이 써야 한다. 가이드 우선(LRN-003)도 3단계 프롬프트에서 적용
7. **봇 켜기 3조건**(RPL-014·LRN-005): 2단계에서 **설계만** 확정 — 조건은 ① 연결 `active` ② AI 키 등록 ③ 학습 예시 1쌍 이상 또는 말투 가이드. 구현은 4단계 설정 화면(F9). 말투 가이드 입력 창도 4단계

### 화면 — 인스타그램 연결 화면에 구역 2개 추가 (9.5)

| 구역 | 내용 | 파일 |
|:---|:---|:---|
| 말투 학습 | 상태(학습 전/학습 중/마지막 학습 시각/실패 사유) · 학습 예시 수 · 수집 범위 · 말투 프로필(읽기 전용) · 참조 예시 12쌍(접힌 목록) · 10쌍 미만 안내(LRN-004) · '다시 학습' 버튼 | `app/views/tone_learnings/_card.html.erb`, `ToneLearningsController#create`(`POST /tone_learning`) |
| 댓글 수집(2단계 임시) | 상태(정상/지연/정지 + 사유·복구 시각) · 마지막 수집 시각 · 대상 게시글 수 · 수집한 댓글 수 | `app/views/comment_collections/_status_card.html.erb` |

- 댓글 수집 구역은 4단계 대시보드(9.2)가 가져간다. 같은 조회(`CommentCollections::StatusQuery`)를 재사용한다
- 학습 중에는 화면 자동 새로고침(연결 검사와 같은 방식). 뷰에서 DB 쿼리 없음 — 컨트롤러가 Query 결과를 넘긴다
- 화면 구성은 UI Bowl(PC) 조회 결과를 `_workspace/ui/ui_reference.md`와 브리핑으로 전달

### 신규 Rule ID (19장)

| Rule ID | 규칙 |
|:---|:---|
| COL-007 | 댓글 수가 바뀌지 않은 게시글은 매 주기 다시 조회하지 않고 1시간마다 1회 새로고침 조회한다 |
| COL-008 | 한 게시글의 댓글 조회가 실패하면 그 게시글만 건너뛰고 나머지 게시글은 계속 수집한다 |
| COL-009 | 수집 주기가 일시 오류로 3회 연속 실패하면 15분간 멈춘 뒤 자동 재개하고 연결 확인을 요청한다 |
| LRN-008 | 말투 프로필 생성에 실패하면 학습 예시만 갱신하고 이전 말투 프로필은 유지한다 |
| LRN-009 | 학습 데이터는 연결된 계정의 최근 게시글 30개(기본값) 범위에서만 추출한다 |

SEC-005 문구 보강: 본문 속 `@멘션`은 `@아이디`로 바꿔 전송

## 위임 계획 (모두 developer-lite·tester-lite·reviewer-lite)

| 순서 | 태스크 | 범위 | Rule ID | PRD 절(행, v0.4 기준) | 단위 테스트 |
|:---|:---|:---|:---|:---|:---|
| 2 | 문서(오케스트레이터) | PRD v0.5, AGENTS.md 200줄 이내, 스킬 색인, UI Bowl 조회 | 전체 | F3 L238–260 · F4 L262–283 · F9 L411–443 · 8.3 L464–466 · 9.5 L553–562 · 10.1 L570–599 · 10.1.1 L618–645 · 10.2 L647–680 · 10.3 L681–693 · 11.1 L719–777 · 12.1 L781–788 · 14장 L872–901 · 16장 L933–966 · 17장 L969–984 · 19장 L1017–1108 | — |
| 3-F1 | 기반(직렬) | 마이그레이션 5개·모델 4개+`bot_settings` 열·네임스페이스 파일 2개·Query 2개 | COL-002, LRN-004·007·009, SEC-004 | 11.1, 8.3 | ❌ |
| 3-F2 | 조회 코어(직렬) | `SyncPostsService`·`ScanPostService`·`SyncRecentPostsService`·오류 대응 | COL-002·006·008, ACC-005, RPL-010, SEC-004 | F4 구현 방식, 10.1.1 | ❌ |
| 3-P | F4C ∥ F3L ∥ UI | 수집 주기 서비스+잡 ∥ 학습 서비스 2개+잡 ∥ 화면(컨트롤러·뷰·헬퍼) | F4C: COL-001·003~009 · F3L: LRN-001·002·004·006~009, SEC-004·005 · UI: LRN-004, SEC-001 | F4·F3·9.5 | ❌ |
| 3-S | 통합(직렬) | 루트·주기 설정·연결 직후 학습 결선·연결 화면 조립·공유 테스트 인프라 | LRN-006, SEC-001 | 9.5 | 공유 인프라만 |
| 7-P | T-C ∥ T-L ∥ T-INT | 테스트 작성(파일 소유권 표)·기존 테스트 보정 — 실행은 `tmp/rt.sh` 직렬 | 전체 | — | ✅ 전담 |
| 7-S | 오케스트레이터 | `bin/rails test`·`bin/rubocop`·`bin/brakeman` 1회 | — | — | — |
| 5~6 | R → F | 리뷰(읽기 전용, diff+1-hop) → 지적만 최소 수정 | 전체 | — | — |

## 결정한 사항 (사용자가 바꿀 수 있음)

1. **병렬 구조**: 기반 2파형(직렬) 뒤 3개 병렬(F4C ∥ F3L ∥ UI) → 통합. F3·F4를 바로 병렬로 돌리면 학습이 수집의 조회 로직을 기다려야 해서 조회 코어를 기반으로 올렸다
2. **변경 감지 방식**: 게시글별 매분 조회 대신 게시글 목록 1회 호출의 `comments_count` 비교 + 1시간 주기 재조회. 사각: 같은 분 안에 삭제와 신규가 동시에 일어나 수가 같으면 최대 1시간 늦게 반영
3. **댓글 수집 상태 구역**을 연결 화면에 임시로 둔다(4단계 대시보드가 가져감) — 2단계 완료 기준('새 댓글 1분 내외 수집')을 화면에서 확인하기 위함. 태스크 선택에서 뺄 수 있다
4. **말투 가이드 입력·봇 켜기 검증은 4단계** — 2단계는 LRN-004 안내 문구와 설계만
5. **AI 전송 시 `@멘션` 치환** — SEC-005 보강
6. **개발 DB에 추가 전용 마이그레이션 적용** — `CREATE TABLE`·`ADD COLUMN`만(F1에서 1회). 운영자의 실제 계정·연결 행은 건드리지 않는다. 실호출은 하지 않는다

## 리스크·운영자 확인 필요

- lite 개발자에게 조회 알고리즘이 복잡 → 기반 파형 분리·명세·리뷰·테스트로 완화. 2회 연속 실패 시 오케스트레이터가 진단해 재위임
- 병렬 구현 중 형제 태스크의 반쪽 파일로 인한 오탐 → 병렬 태스크는 자기 파일 `bin/rubocop`만, 전체 검증은 통합 뒤 오케스트레이터가 한다. fan-out 전 작업 트리 백업
- 미확인 API 동작(대댓글 묶음 잘림·최신순 엄격성·숨긴 댓글) → 14장에 기록. 운영자가 실계정으로 확인
- 운영 주기 작업(매분 수집·주 1회 학습)은 운영 배포 뒤에만 돈다 — 개발 환경은 잡 어댑터가 `:async`. 개발에서는 '다시 학습' 버튼(연결 직후 학습이 최근 30개 게시글을 수집)과 `bin/rails runner "CollectCommentsJob.perform_later"`로 확인
- Z.ai API 키가 등록되지 않으면 프로필 생성은 'AI 키 미등록' 실패 안내(운영자 할 일: `ZAI_API_KEY` 등록)

## 제약(브리핑 필수)

- 개발 DB(`storage/development.sqlite3`)에 실제 운영자 계정·연결이 있다 — 초기화·삭제·행 수정 금지. 마이그레이션은 추가 전용만
- 개발 DB의 토큰으로 외부 API를 호출하지 않는다. 검증은 테스트 환경의 가짜 응답으로만 한다(PRD 12.6, SEC-004)
- 운영자의 개발 서버(3000)는 종료하지 않는다. 실행 검증 서버는 3100 포트
- 테스트는 직렬(`tmp/rt.sh`)로 한 번에 하나만. 산출물(`_workspace/`)에 토큰·API 키·사설 주소를 적지 않는다(공개 저장소)
- 병렬 태스크 공통 제약: 소유권 화이트리스트 밖 파일 수정 금지 · 자기 파일 단위 린트만 · `bin/rails generate migration`·전체 테스트·서버 기동 금지 · 문서 수정 금지 · 테스트 파일 작성 금지 · `git checkout`·`restore`·`stash`·`git show HEAD:`로 워크트리 되돌림 금지

## 검증

- 3-F1·3-F2·3-S 뒤: `bin/rubocop` 0 · `bin/rails zeitwerk:check` · 기존 테스트(3-S 뒤에는 깨질 수 있음 → 7-P에서 보정)
- 7-S·4 게이트: `bin/rails test` 통과 · `bin/rubocop` 0 · `bin/brakeman` 0 경고
- Phase 8: 테스트 환경 서버(3100) + 테스트 DB 가짜 데이터로 ① 연결 화면에 두 구역 렌더 ② `POST /tone_learning` → 303(잡은 큐에만 쌓임) ③ 로그에서 외부 호스트 0건
- 완료 기준(15장): 과거 대댓글로 말투 프로필 생성, 새 댓글 1분 내외 수집 — 실계정 확인은 운영자 몫
