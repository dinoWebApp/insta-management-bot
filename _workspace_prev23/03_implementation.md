# 구현 기록 — 답방 도우미(목록만)(2026-12-28)

## 배경

- 답방(내 게시글에 댓글 단 계정 방문 → 그 계정에 댓글)을 수동으로 지원. 공식 API 제약 조사(2026-12-28): 상대 게시물 조회(business_discovery)는 Facebook Login 방식 전용(이 앱은 Instagram Login — PRD 10.1.1 전환 불가)·상대 게시물에 댓글 생성 엔드포인트 없음·상대 게시물 댓글 목록 미제공 → **자동 답방 불가, 목록만 구현**(사용자 확정: "목록만" — 문구 초안 생성 제외). 외부 API 호출 0.
- 사용자 확정 설계: 계정당 1행·새 댓글 시 자동 재대기·표시 기준 최근 30일(데이터는 이력 유지)·완료 섹션 접힘 기본.

## 변경 파일

| 파일 | 내용 |
|:---|:---|
| `db/migrate/20261228043432_create_reciprocal_visits.rb` | username(유니크 인덱스)·reciprocated_at — 완료 누른 계정만 행(sparse). 테스트 DB만 반영, 개발 DB는 운영자/배포 몫 |
| `app/models/reciprocal_visit.rb` | mark_done!(upsert 멱등)·remove!(조용한 해제)·username 검증 |
| `app/queries/reciprocal_visits/accounts_query.rb` | Row Struct 8필드+Result(rows·pending_count). 30일 창(now-30.days·Time.current Seoul)·top_level·**owner 제외·빈 username 제거·visible(삭제분 제외 — 리뷰 WARNING 1·2 반영)**·Ruby 그룹핑(SQLite group+join 회피·30일 창 상한 — 주석 기록)·includes N+1 회피·pending 먼저 최신순 |
| `app/controllers/reciprocal_visits_controller.rb` | index·create·undo — username POST 본문 파라미터(닷 세그먼트 문제 회피)·빈 값/공백/@접두사 정규화·303 |
| `app/views/reciprocal_visits/index.html.erb` | max-w-3xl·shared/card·프로필 링크(instagram.com/아이디 — u() 인코딩·target _blank rel noopener)·게시글 링크·distance_of_time_in_words·[답방 완료]/[완료 해제] button_to·완료 details 접힘·빈 화면 문구 |
| `config/routes.rb` | get list·post create·post undo 3줄 |
| `app/views/layouts/application.html.erb` | 사이드바 "답방"(데스크톱·모바일) |
| `app/controllers/dashboards_controller.rb` + `show.html.erb` | @reciprocal_pending_count·"답방 대기 N명" 카드(0명 미표시·DSH-002) |
| 테스트 4파일 | 모델 6·쿼리 13(travel_to 시계 고정 — 재대기·30일 경계·owner/빈 username/삭제분 제외)·컨트롤러 10(비로그인 차단 등)·대시보드 2 + 빈 픽스처 |
| `PRD.md`(오케스트레이터) | 9.6·11.4·15.2 |

## 구현 중 해소한 결함(자체)

1. 뷰가 Struct에 없는 pending?/done? 호출 → status 비교로 수정
2. 테스트 setup 무조건 log_in_as가 SEC-001 비로그인 테스트 무력화 → 로그인 필요 테스트로 이동
3. upsert 갱신 테스트 기대값 오류(travel 뒤 1.hour.from_now) → Time.current 기준
4. 빈 username POST params.require → 400 ParameterMissing 대신 params[:username]+alert 303 방어
