# 플랜 — 답방 대기 행 "이전 댓글들 보기" 드롭다운(2026-12-28)

- 모드: 절약(lite) · 규모: **Fast** · 배치 이름: 답방 이전 댓글 드롭다운

## 요청

답방 대기 목록의 각 행에 "이전 댓글들 보기"를 눌러 해당 계정이 쓴 이전 댓글들을 드롭다운으로 보여준다.

## 설계

1. **AccountsQuery** — Row Struct에 `recent_comments` 추가: `grouped_comments`에서 이미 메모리에 올라온 댓글 배열을 그대로 전달(추가 쿼리·N+1 없음). 표시용 Struct `RecentComment(at, text, post_caption)` — **최신순** 정렬(행 목록 정렬과 동일 감각).
2. **뷰(app/views/reciprocal_visits/index.html.erb)** — 대기 목록 각 행의 본문 아래에 `<details>`(접힘 기본 — 앱 기존 패턴·UI Bowl 아코디언 참조: 네이버 웹툰 알림·채널톡):
   - summary: "이전 댓글들 보기(총 N건)" — **comments_count >= 2일 때만 표시**(1건이면 마지막 댓글만 보이는 현재 화면과 동일해 불필요)
   - 내용: 댓글별 최신순 — 날짜(MM-DD HH:mm)·댓글이 달린 게시글 캡션(truncate)·댓글 본문(break-words 전체)
   - 완료 섹션에는 추가하지 않는다(요청은 대기 목록 기준)
3. **테스트** — 쿼리: recent_comments 최신순·내용(게시글 캡션 포함)·1건 계정에서도 Struct 정상. 컨트롤러 렌더: 댓글 2건 이상 계정에서 "이전 댓글들 보기" 노출·1건 계정에서 미노출.
4. **PRD** — 9.6 답방 대기 목록 행에 "이전 댓글들 보기(접힘)" 한 줄(오케스트레이터).

## 대상 파일

| 파일 | 변경 |
|:---|:---|
| `app/queries/reciprocal_visits/accounts_query.rb` | Row Struct+RecentComment Struct 전달 |
| `app/views/reciprocal_visits/index.html.erb` | details 드롭다운 |
| `test/queries/reciprocal_visits/accounts_query_test.rb`·`test/controllers/reciprocal_visits_controller_test.rb` | 케이스 추가 |
| `PRD.md`(오케스트레이터) | 9.6 갱신 |

## 검증

- 스코프: 쿼리·컨트롤러 테스트(RAILS_ENV=test·tmp/rt.sh) + `bin/rubocop`
- 게이트: 전체 테스트·RuboCop·Brakeman(오케스트레이터)
