# T-C 댓글 수집 도메인 테스트 보고 (Batch B 7-P)

날짜: 2026-12-11 · 실행: `tmp/rt.sh` 직렬화 래퍼 사용

## 최종 실행 결과

```
87 runs, 385 assertions, 0 failures, 0 errors, 0 skips
bin/rubocop (9개 테스트 파일) — no offenses
```

외부 API 실호출 0건 — FakeCollectionClient 주입 + WebMock 스텁만 사용(PRD 12.6).

## 파일별 테스트 수

| 파일 | 테스트 수 |
|:---|:---|
| test/models/instagram_post_test.rb | 10 |
| test/models/instagram_comment_test.rb | 5 |
| test/models/collection_state_test.rb | 14 |
| test/services/comment_collections/sync_posts_service_test.rb | 10 |
| test/services/comment_collections/scan_post_service_test.rb | 16 |
| test/services/comment_collections/sync_recent_posts_service_test.rb | 6 |
| test/services/comment_collections/run_cycle_service_test.rb | 17 |
| test/jobs/collect_comments_job_test.rb | 5 |
| test/queries/comment_collections/status_query_test.rb | 6 |

## Rule ID별 커버리지

| Rule ID | 정상 | 경계 | 예외 |
|:---|:---|:---|:---|
| COL-001 | 봇 꺼짐에도 주기 실행·수집(잡·서비스) | 봇 켜짐 collected_with_bot_on=true | — |
| COL-002 | 댓글·게시글 유일 저장, 멱등(같은 응답 2회) | 유일성 검증(taken) | — |
| COL-003 | 기간 내 저장, since=기간−1일 | 정확히 30일 경계 포함 | 기간 밖·STORY 제외 |
| COL-004 | 복구 시각 기록·자동 재개, 학습 진입점 Paused | 복구 분 없으면 기본 15분, 경계에 풀림 | 한도 초과 → Paused, 잡 재시도 없음 |
| COL-005 | status 4종(next_run_at 포함) | 정확히 3배는 정상 | 연결 오류 → stopped+connection_error 메시지 |
| COL-006 | 5페이지 capped·커서 이어 보기, 대댓글 댓당 5·조회당 10 상한 | 마지막 페이지 반복 호출 없음(회귀), 주기 50페이지(11번째 게시글 미룸) | 상한 초과 이어 보기는 예외 없이 생략 |
| COL-007 | 안 바뀐 게시글 스킵, 변경 조회 새 행 없는 페이지에서 멈춤 | 커서 남은 게시글 계속 대상, 여러 주기 새로고침 → comments_count nil | 멈춘 페이지 대댓글 이어 보기 없음 |
| COL-008 | 일시 오류는 그 게시글만 실패·다음 주기 재시도 | 미분류 오류 1시간 경계 | 실패 페이지 커서 보존(2페이지 실패) |
| COL-009 | 실패 1회 카운트, 성공 시 0 리셋 | 3회 경계 | 3회째 15분 멈춤 + CheckInstagramConnectionJob 1건(잡), 2회까지 미요청 |
| 시작 가드 | 순서: no_connection → connection_error(API 0건) → paused → not_due → locked | 5초 여유·3분 잠금 경계 | 어떤 결과든 잠금 해제 |
| ACC-005·RPL-010 | 조회 중 190·368 → 연결 error + 봇 정지(서비스·잡) | — | — |
| ACC-007 | 주기 시작 뒤 토큰 교체 시 연결 기록 안 함 | — | — |
| SEC-004 | paging.next 토큰·access_token이 어떤 열에도 없음 | — | — |
| LRN-002 | 기존 행 author_kind·collected_with_bot_on·created_at·parent_id·username·commented_at 불변, 본문·좋아요·숨김·last_seen만 갱신, new_comments 0 | — | — |
| 저장 세부 | replies.data 상위 연결 저장, 잘린 묶음 GET replies 이어 보기, 삭제 표시(마지막 시작 뒤 미확인만), 작성자 구분(@·대소문자) | — | — |
| 모델 | 검증·scope·derive_author_kind·story?·refresh_due?·change_scan_due?(nil≠0)·scan_retryable?·due?·잠금·record_failure!·status | 5초/3분/1시간/3회/3배 경계 | — |

## 발견한 앱 결함

없음 — 모든 테스트가 앱 코드 수정 없이 통과했다. (테스트 작성 중 앱 동작 확인 사항: `Result#pages`는 실패한 페이지 호출 시도도 1로 센다 — API 호출 수 기준으로 일관적이어서 테스트가 앱 동작에 맞춰 단언했다. COL-006 페이지 예산 산정에는 성공·실패 모두 반영되어 문제 없음.)

## 커버하지 못한 항목

- 운영 Solid Queue에서의 `config/recurring.yml` 매분 틱 동작(개발 환경 잡 어댑터 :async — 운영 확인 대상)
- 진짜 Instagram API 응답과의 필드 차이(게시물 유형 값·숨긴 댓글·대댓글 묶음 잘림 실형태) — 14장 운영자 실계정 확인 항목
- 시스템 테스트(화면) — T-INT 담당
