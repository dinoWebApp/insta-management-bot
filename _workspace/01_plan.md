# 플랜 — 답방 도우미(목록만) (2026-12-28)

- 모드: 절약(lite) · 규모: **Standard** · 배치 이름: 답방 도우미

## 배경 · 제약

- 답방 = 내 게시글에 댓글 단 계정을 방문해 그 계정 최근 게시물에 댓글 달아주는 상호 교류.
- **공식 API 한계 확인**(2026-12-28): 상대 게시물 조회(business_discovery)는 Facebook Login 방식 전용(이 앱은 Instagram Login — PRD 10.1.1 전환 불가)·상대 게시물에 댓글 생성 엔드포인트 없음·상대 게시물 댓글 목록 미제공·내가 남 게시물에 단 댓글 읽기 불가 → **자동 답방은 구현 불가, 수동 답방 지원(목록)만**. 비공식 자동화는 SEC-006·계정 제한(RPL-010) 리스크로 하지 않는다.
- 사용자 확정 설계: ① 계정당 1행 — 마지막 댓글 시각이 답방 완료 시각보다 나중이면 자동 재대기 ② 표시 기준 최근 30일(수집 대상 기간과 동일 — COL-003) — 30일 지나면 화면에서 자동 사라짐(데이터는 이력 유지) ③ 완료 섹션은 접힘 기본 ④ 문구 초안 생성은 하지 않음("목록만").

## 설계

1. **마이그레이션 1개** — `reciprocal_visits` 표: `username`(string, null:false, 유니크 인덱스)·`reciprocated_at`(datetime, null:false)·timestamps. 답방 완료를 누른 계정만 행이 생긴다(sparse). 추가 전용(PR 12.6 — 열 추가만).
2. **모델** `ReciprocalVisit` — username 유일 검증. `mark_done!(username, at:)` upsert(find_or_create_by → reciprocated_at 갱신)·`remove!(username)`. 마지막 댓글 시각은 instagram_comments에서 계산하므로 저장하지 않는다.
3. **쿼리** `ReciprocalVisits::AccountsQuery` (app/queries/reciprocal_visits/) — 기준: `instagram_comments` 최상위(top_level)·운영자 댓글(author_kind owner) 제외·최근 30일(Time.current 기준 — DSH-001)·username별 group: MAX(created_at)=마지막 댓글 시각·COUNT·마지막 댓글 내용·게시글(캡션·permalink). LEFT JOIN reciprocal_visits로 상태 판정: **대기 = 기록 없음 또는 reciprocated_at < 마지막 댓글 시각 / 완료 = reciprocated_at >= 마지막 댓글 시각**. 정렬: 대기 먼저·마지막 댓글 최신순. 결과 Struct(username·last_commented_at·comments_count·last_comment_text·post_caption·post_permalink·status·reciprocated_at) + `pending_count`(대시보드 카드용).
4. **컨트롤러** `ReciprocalVisitsController`(복수형) — `index`(목록)·`create`(답방 완료 — username을 **POST 본문 파라미터**로 받음: 아이디에 닷(.)이 포함되면 URL 세그먼트에서 format으로 해석되는 문제 회피)·`undo`(완료 해제 — 동일하게 본문 파라미터). 액션 10줄 이내·서비스 불필요(모델 메서드 호출 수준). 리다이렉트는 reciprocal_visits_path.
5. **라우트** — `get "reciprocal_visits"` · `post "reciprocal_visits", to: "reciprocal_visits#create"` · `post "reciprocal_visits/undo", to: "reciprocal_visits#undo"`.
6. **화면** `app/views/reciprocal_visits/index.html.erb` — page_title("답방")·대기 목록 행: 인스타 프로필 링크(https://www.instagram.com/{username}/ — target _blank)·마지막 댓글(truncate)·댓글 단 게시글 캡션(truncate)·마지막 댓글 시각(distance_of_time_in_words — ko.yml 블록 이미 있음)·[답방 완료] 버튼(button_to POST — 되돌릴 수 있어 confirm 없음·turbo_frame _top) / **완료 섹션: `<details>` 접힘 기본**(요약에 건수·행에 [완료 해제]) / 빈 화면: "최근 30일에 댓글을 단 계정이 없습니다"(12.5 — 색만으로 전달 금지·문구로). 폭 max-w-3xl(content_for :container_width). UI Bowl 참조: 관리 목록 패턴(행=프로필·마지막 활동·상태·액션, 빈 화면 안내 — Npay 부동산 관심 목록·뮤즈바이 인플루언서 목록) — 기존 공용 파셜(card·status_badge·빈 화면) 재사용.
7. **내비·대시보드** — 사이드바에 "답방" 항목 추가(대시보드·댓글함·설정과 나란히). 대시보드에 "답방 대기 N명" 카드 추가(0명이면 표시 생략 or 회색 — 조치 필요 항목만이 경고 영역 원칙 DSH-003이라 카드는 답방 화면 링크로: DSH-002 클릭→이동 패턴).
8. **PRD** — 9.6 답방 도우미(화면·자동 재대기 규칙·30일 기준·완료 접힘)·11.4 reciprocal_visits 저장 구조·15.2 백로그에 "답방 도우미(2026-12-28 구현 — 9.6)" 표기. 오케스트레이터 직접.
9. **테스트** — 모델(upsert 갱신·유니크)·쿼리(대기/완료 판정·**새 댓글 → 자동 재대기**·owner 제외·30일 경계 — **시계 고정 travel_to 필수**(실측 교훈: 나노초 잘림으로 경계 판정 뒤집힘)·빈 목록·pending_count)·컨트롤러(인증·완료 등록·해제·미존재 username). fixtures: `test/fixtures/reciprocal_visits.yml` 빈 파일(주석만) 규약.

## 대상 파일

| 파일 | 변경 |
|:---|:---|
| `db/migrate/*_create_reciprocal_visits.rb` + `db/schema.rb` | 신규 표 |
| `app/models/reciprocal_visit.rb` | 신규 |
| `app/queries/reciprocal_visits/accounts_query.rb` | 신규 |
| `app/controllers/reciprocal_visits_controller.rb` | 신규 |
| `app/views/reciprocal_visits/index.html.erb` | 신규 |
| `config/routes.rb` | 라우트 3줄 |
| `app/views/layouts/application.html.erb`(또는 사이드바 파셜) | 내비 1항목 |
| `app/views/dashboards/*` + `app/controllers/dashboards_controller.rb` | 답방 대기 카드 |
| `test/` 3~4파일 + fixtures | 신규·추가 |
| `PRD.md`(오케스트레이터) | 9.6·11.4·15.2 |

- Rule ID/문서: DSH-001(한국 시간)·DSH-002(클릭→이동)·COL-003(30일 기준 정합)·PRD 12.6(외부 호출 없음 — 이 기능은 외부 API 호출이 전혀 없다)·SEC-001(로그인 필수)

## 검증

- 스코프: 모델·쿼리·컨트롤러 테스트(RAILS_ENV=test·단일 프로세스·tmp/rt.sh)
- 게이트: 전체 테스트·RuboCop·Brakeman · 실행 검증(3100 테스트 서버 브라우저 실측 — 목록·완료·해제·재대기·빈 화면) 시 시드 재실행(tmp/seed_phase8.rb)
