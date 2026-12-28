# 구현 기록 — 이전 댓글 드롭다운(Fast)(2026-12-28)

## 요구

답방 대기 목록 각 행에서 해당 계정의 이전 댓글들을 접힘 드롭다운으로 보기. UI Bowl 아코디언 참조(네이버 웹툰 알림·채널톡 — 행 제자리 펼침)·앱 기존 details 패턴 확장.

## 변경

| 파일 | 내용 |
|:---|:---|
| `app/queries/reciprocal_visits/accounts_query.rb` | RecentComment Struct(at·text·post_caption)·Row에 recent_comments — 목록 생성 시 이미 로드된 comments 배열(reverse로 최신순) 재사용, **추가 쿼리 0** |
| `app/views/reciprocal_visits/index.html.erb` | 대기 행 왼쪽 div 내 details(2건 이상만·summary "이전 댓글들 보기(총 N건)") — 날짜·게시글 캡션(truncate)·본문(break-words·pre-line) 최신순. 완료 섹션 무변경 |
| 테스트 2파일 | 쿼리(3건 최신순+캡션·1건 Struct)·컨트롤러(2건 렌더·1건 미렌더) 4건 추가 |

## 게이트

- 스코프: 27 runs / 85 assertions / 0 failures
- 전체: **745 runs / 3,195 assertions / 0 failures** · RuboCop 0 · Brakeman 0

## 이관

- 완료 섹션에도 같은 드롭다운이 필요해지면 뷰 파셜 추출로 확장(현재는 요청 범위인 대기 목록만)
