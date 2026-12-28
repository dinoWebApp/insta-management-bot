# 테스트 기록 — 이전 댓글 드롭다운(Fast)(2026-12-28)

| 항목 | 결과 |
|:---|:---|
| 스코프(쿼리·컨트롤러) | 27 runs, 85 assertions, 0 failures |
| 전체 테스트 | **745 runs, 3,195 assertions, 0 failures, 0 errors, 0 skips** |
| `bin/rubocop` | 177 files, no offenses |
| `bin/brakeman` | No warnings found |

## 커버리지(신규)

- 쿼리: 댓글 3건 계정 recent_comments 3건·최신순(첫 항목 = 마지막 댓글)·post_caption 포함 / 1건 계정 Struct 정상
- 컨트롤러 렌더: 2건 이상 계정 "이전 댓글들 보기" 노출 / 1건 계정 미노출

## 운영 확인 항목(배포 뒤)

- 답방 대기 목록에서 여러 번 댓글 단 계정(예: 총 N회 표시 행)의 "이전 댓글들 보기(총 N건)" 펼침 — 날짜·게시글·본문 표시
- 1건 계정 행에는 드롭다운이 안 보임
