# 03_implementation.md — Batch B(2단계) 구현 요약 (2026-12-11)

파형별 상세 기록은 `_workspace/parallel/<태스크>/`에 있다(F1·F2·F4C·F3L·UI의 `03_implementation.md`, T-C·T-L·T-INT의 `07_test_report.md`).

## 범위

말투 학습(F3)과 댓글 수집(F4). 파이프라인: 문서 → 3-F1(기반·직렬) → 3-F2(조회 코어·직렬) → 3-P(F4C ∥ F3L ∥ UI) → 3-S(통합) → 7-P(T-C ∥ T-L ∥ T-INT) → 7-S. 전 과정 developer-lite·tester-lite(절약 모드).

## 저장 구조 (마이그레이션 5개 — 표·열 추가 전용, PRD 11.2)

- `instagram_posts`(게시글: API 댓글 수 기준선·조회 상태·커서·실패 기록) · `instagram_comments`(댓글·대댓글: 작성자 구분 `visitor`/`owner`/`bot`, 처음 수집 시 봇 켜짐 여부, 삭제 표시) · `collection_states`(수집 상태 1행) · `tone_examples`(학습 예시 쌍) · `bot_settings` 학습 열 5개
- 마이그레이션은 표·열 추가 전용이라 기존 행을 건드리지 않는다(3-F1 통합 때 개발 DB의 기존 행 1행씩이 그대로인 것을 확인). 다만 Phase 8에서 오케스트레이터 실수로 개발 DB의 행이 지워졌다 — 아래 '개발 DB 사고'와 `_workspace/08_run_report.md`

## 구현 결과 (app/)

| 영역 | 파일 |
|:---|:---|
| 모델 | `app/models/instagram_post.rb` · `instagram_comment.rb` · `collection_state.rb` · `tone_example.rb` · `bot_setting.rb`(학습 상태) |
| 수집 도메인 | `app/services/comment_collections.rb`(상수·`PostEntry`·오류 공동 대응), `app/services/comment_collections/{sync_posts,scan_post,sync_recent_posts,run_cycle}_service.rb`, `app/jobs/collect_comments_job.rb`, `app/queries/comment_collections/status_query.rb` |
| 학습 도메인 | `app/services/tone_learnings.rb`(상수·멘션 치환·실패 안내), `app/services/tone_learnings/{build_examples,generate_profile}_service.rb`, `app/jobs/learn_tone_job.rb`, `app/queries/tone_learnings/summary_query.rb` |
| 화면 | `app/controllers/tone_learnings_controller.rb`, `app/views/tone_learnings/_card.html.erb`·`_reference_examples.html.erb`, `app/views/comment_collections/_status_card.html.erb`, `app/helpers/tone_learnings_helper.rb`·`comment_collections_helper.rb` |
| 통합 결선 | `config/routes.rb`(`resource :tone_learning, only: :create`), `config/recurring.yml`(운영: `collect_comments` 매분, `learn_tone` 월요일 04시 서울), `app/jobs/verify_connection_job.rb`(검사 통과 뒤 `LearnToneJob` 큐잉), `app/controllers/instagram_connections_controller.rb`·`app/views/instagram_connections/show.html.erb`(두 카드 렌더·학습 중 자동 새로고침) |

## 핵심 동작

- **수집 주기**(`CollectCommentsJob` → `RunCycleService`): 시작 가드(연결 없음·연결 오류·멈춤·주기 전·잠금) → 게시글 목록 동기화(대상 기간 + 1일 여유, `STORY` 제외) → 댓글 수 비교로 변경 조회·새로고침 조회를 최신순으로(주기당 합계 50페이지, 게시글·조회 1회당 최상위 댓글 최대 5페이지, 대댓글 이어 보기 댓글당 5·조회 1회당 10페이지) → 상태 기록. 재시도하지 않는다(멈춤·백오프가 상한). 한도 초과 시 복구 시각까지 멈추고, 주기 3회 연속 실패 시 15분 멈춤과 연결 확인 잡 요청
- **조회 코어**(`ScanPostService`): 변경 조회는 새 행이 없는 페이지에서 멈추고 댓글 수를 API 값으로 맞춘다. 새로고침 조회는 커서로 이어 보고 끝나면 사라진 댓글을 삭제 표시하며, 여러 주기에 걸치면 댓글 수를 비워 변경 조회를 유도한다. `paging.next` URL은 쓰지 않고 커서 값만 쓴다(SEC-004). 기존 행은 작성자 구분·봇 켜짐·처음 수집 시각을 덮지 않는다(LRN-002 계약)
- **말투 학습**(`LearnToneJob`): 수집 도메인 공개 진입점(`SyncRecentPostsService`)으로 최근 게시글 30개의 댓글을 가져와 방문자 최상위 댓글 → 계정주인 대댓글 쌍을 통째로 다시 만들고(LRN-001·002·009), 최신 50쌍을 Z.ai에 보내 7항목 말투 프로필을 만든다(`@멘션`은 `@아이디`로 치환, 작성자 아이디 미전송 — SEC-005). 실패 코드 15종과 안내 문구는 `ToneLearnings::FAILURE_MESSAGES`. 재시도는 Z.ai 한도·일시와 Instagram 일시 오류만 30초 뒤 1회
- **화면**: 연결 화면에 말투 학습 카드(상태 배지·실패 안내·예시 수·수집 범위·말투 프로필·참조 예시 접힌 목록·10쌍 미만 안내·다시 학습 버튼)와 댓글 수집 상태 카드(상태·사유·복구 시각·마지막 수집·대상 게시글·수집한 댓글·다음 수집) 추가. 구성은 UI Bowl 참조(`_workspace/ui/ui_reference.md`)

## 리뷰(Phase 5~6) — CHANGES_REQUESTED → 수정 → 재리뷰 APPROVED

1차 리뷰 BLOCKER 0 / MAJOR 2 / MINOR 5 / SUGGEST 3, 재리뷰 APPROVED(MINOR 1건 신규·비차단 → 오케스트레이터가 바로 수정). 상세는 `_workspace/05_review.md`, 수정 기록은 `_workspace/parallel/R-FIX/06_fix.md`.

| 지적 | 수정 |
|:---|:---|
| M1 대댓글 이어 보기 상한 밖의 살아 있는 계정주인 대댓글이 삭제 표시돼 학습에서 빠진다 | 삭제 표시를 스레드 단위로 — 상위 댓글의 대댓글을 끝까지 본 때만 그 스레드에서 보지 못한 것을 표시(`reconcile_threads`·`mark_unseen_replies_deleted`). 상한으로 끝까지 보지 못한 스레드는 표시하지 않는다 |
| M2 학습이 수집 잠금 없이 돌아 수집 주기와 같은 게시글을 동시에 스캔한다 | 학습 진입점이 게시글마다 수집 잠금을 얻고 놓는다(`with_collection_lock` — 못 얻으면 `busy_posts`로 건너뛴다). 저장은 `RecordNotUnique`·`RecordInvalid`를 잡아 재조회·갱신 경로로 보낸다 |
| MINOR 1~5 | 늦게 끝난 주기가 남의 잠금을 지우지 않는다(`release_lock!(locked_at:)`) · API 댓글 수가 없는 게시글은 변경 조회 대상이 아니다 · 작성 시각 없는 쌍은 건너뛴다 · 학습 선점을 조건부 UPDATE로 원자화(`claim_learning!`) · 연결이 '오류'면 인스타그램을 부르지 않고 `connection_broken` |
| 재리뷰 MINOR | 학습 잠금 시각을 실행 시작 시각이 아니라 잠금을 얻는 때의 시계로 찍는다(3분 넘게 도는 학습의 잠금이 takeover되지 않게) |

PRD에는 수정과 함께 반영했다: F3 학습 데이터 수집의 잠금(L257)·오류 연결(L261)·원자적 선점(L262), F4 새로고침 조회의 삭제 표시 범위(L301), 11.2 `deleted_on_instagram` 정의(L860).

## 구현·검증 중 찾아 고친 결함

| 결함 | 찾은 방법 |
|:---|:---|
| 대댓글 묶음(`replies.data`) 미저장 | F2 코드 대조 |
| 새로고침 조회가 마지막 페이지에서 첫 페이지를 상한까지 재호출 | F2 스모크(가짜 클라이언트) |
| 키워드 전용 모델 메서드를 위치 인자로 호출(`ArgumentError`) 4건 — 학습 진입점 2건, F1 Query 2건(연결된 상태의 연결 화면이 깨짐) | F2 스모크·통합 게이트·전체 검색 |
| `LearnToneJob` 재시도 미동작(마지막 `rescue StandardError`가 재시도 대상을 삼킴) | 테스트(T-L) |
| 리뷰 MAJOR 2건·MINOR 5건·재리뷰 MINOR 1건(위 표) | 코드 리뷰 |

## 검증

- 테스트 **378 runs·1,809 assertions·0 failures** · RuboCop 112 files·0 · zeitwerk 통과 · Brakeman 0 경고 — 리뷰 수정 뒤 최종 재실행(상세: `_workspace/07_test_report.md`)
- 스모크(테스트 환경·가짜 응답): 조회 코어 38개, 진짜 클라이언트·잡 종단 간 33개
- 실행 검증(테스트 환경 서버 3100): 화면·요청·상태별 화면·위조 방지까지 33개 확인 통과, 외부 API 호출 0건(상세: `_workspace/08_run_report.md`)

## 개발 DB 사고 (Phase 8, 2026-12-11)

실행 검증 스크립트의 시드 실행 줄에 `RAILS_ENV=test`가 빠져 있어, 행을 전부 지우는 가짜 데이터 시드가 개발 DB에서 실행됐다. 개발 DB의 운영자 계정·인스타그램 연결(암호화 토큰)·연결 검사 이력·봇 설정 각 1건이 지워지고 가짜 데이터로 바뀌었다(실제 API 호출 없음, 운영 DB는 영향 없음). `log/development.log`에 남은 원래 SQL 13건으로 복원본을 만들어 검증했다(`tmp/restore/development.restored.sqlite3`) — **적용은 사용자 승인 대기**다. 경과와 재발 방지는 `_workspace/08_run_report.md`.

## 다음 단계로 넘기는 것

- 4단계: 말투 가이드 입력 창, 봇 켜기 검증 서비스(RPL-014·LRN-005 — 판정 기준은 PRD F9에 확정), 댓글 수집 상태 구역은 대시보드(9.2)가 가져감, `ko.yml` 속성명
- 3단계: 봇 답글은 발송 직후 `author_kind=bot`으로 저장(수집이 덮지 않는다), '발견 시점' = 댓글 `created_at`, '봇 꺼짐 기간' = `collected_with_bot_on`, 참조 예시 `ToneExample.newest_first.limit(12)`
- 리뷰 SUGGEST 3건(제품 판단 필요): 숨김 댓글에 단 계정주인 답글을 학습 쌍에서 뺄지(17장 #13) · 학습 동기화의 주기당 총 페이지 예산 · '수집한 댓글' 수의 기준(삭제 표시 행 포함 여부)
- 테스트 후속: 위조 방지를 켠 통합 테스트 1~2건(지금은 실행 검증 스크립트에서만 확인)
- 운영자 몫: 개발 DB 복원 적용 승인, `ZAI_API_KEY` 등록, 실계정 확인(PRD 14장 #8~#11), 운영 배포 뒤 주기 작업 확인
