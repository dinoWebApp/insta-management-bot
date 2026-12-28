# 리뷰 기록 — 답방 도우미(목록만)(2026-12-28)

## 판정 — APPROVED (BLOCKER 0 · CRITICAL 0 · WARNING 3)

## 통과 확인

- **SEC-001**: ReciprocalVisitsController가 require_login 상속(skip은 sessions·setups뿐)·비로그인 차단 테스트 실유효(setup 무조건 로그인 제거 확인)
- **SEC-004·XSS**: username은 공개 데이터·뷰에 raw/html_safe 없음·프로필 링크 u() 인코딩·Brakeman 0
- **핵심 판정 로직**: reciprocated_at >= 마지막 댓글 시각 → done / 미만·기록 없음 → pending — 동일 시각 경계·새 댓글 자동 재대기·정렬·pending_count 전부 travel_to 시계 고정 테스트로 실동작 검증
- **DSH-001/002/003**: Time.current(Seoul) 30일 창·카드 클릭 이동·0명 미표시(테스트 2케이스)·created_at(수집 시각) 기준은 기존 관례와 일치
- **COL-003**: 30일 창 = 수집 대상 기간 동일·29일 포함 31일 제외
- **CSRF·Turbo**: button_to 표준 폼·본문 username(닷 세그먼트 회피)·303·turbo_frame _top·라우트 format 세그먼트 없음
- **아키텍처**: 단방향 의존·네이밍 규약·N+1 없음(includes)·Ruby 그룹핑은 30일 창 상한으로 합리적(주석 기록)·멱등(upsert·조용한 해제)
- 외부 API 호출부 전무(PRD 12.6 준수 — 이 기능은 로컬 조회만)

## WARNING

| # | 내용 | 처리 |
|:---|:---|:---|
| 1 | 빈 username("") 유령 pending 행 — 수집이 `item["username"].to_s`라 API 생략 시 "" 그룹 생성·`instagram.com//` 링크·mark_done!("") 불가로 카드 부풀림(실측 재현) | **반영** — 쿼리에 where.not(username: [nil, ""]) + 테스트 |
| 2 | deleted_on_instagram 댓글이 "마지막 댓글"로 표시 가능 — 대시보드 관례(.top_level.visible) 미적용 | **반영** — .visible 추가 + 테스트 |
| 3 | dashboards#show 계속 성장(22줄) — 배정만 추가라 위험 없음 | 이관 — 다음 변경 시 지표 Query 추출 기회 |

## 이관

- deleted_on_instagram: 답방 목록에서 완전 제외했음(반영 후) — "지운 댓글도 답방 대상인지"가 의미 있으면 운영 관찰 뒤 재검토
- dashboards#show 지표 Query 추출(WARNING 3)
- 개발 DB 마이그레이션 미반영 — 운영자가 bin/rails db:migrate(추가 전용 표) 또는 배포 절차가 반영
