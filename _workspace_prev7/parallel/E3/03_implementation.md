# Batch E — 파형 E3 구현 기록 (댓글함·로그인·연결·최초 설정 리퍼블리싱)

E1 디자인 기반(사이드바 레이아웃·shared/card·status_badge) 적용. **기능·로직·문구 의미 변경 없음 — 시각 계층만 재구성.** 문구 변경 0건(페이지네이션 "이전 페이지/다음 페이지" → "이전/다음" 축약, 현재 페이지 숫자는 주색 강조 뱃지로 분리 — 텍스트 단언 없음 확인 후 변경).

## 변경 파일 (화이트리스트 내)

- `app/views/comment_inboxes/index.html.erb` — 인라인 h1 제거 → `page_title("댓글함")`(E1 레이아웃 헤더 h1). 테이블 컨테이너 `rounded-xl shadow-sm`, 빈 화면 `rounded-xl p-12`
- `app/views/comment_inboxes/_tabs.html.erb` — 칩 스타일: 활성 `bg-indigo-600 text-white`, 비활성 회색 테두리·hover. `nav[aria-label='상태 필터']` 7링크 유지(테스트 계약)
- `app/views/comment_inboxes/_filters.html.erb` — 필터 바를 카드형(`rounded-xl border bg-white p-4 shadow-sm`)으로 감쌈. 검색 필드에 돋보기 SVG 아이콘. 적용 버튼 `bg-indigo-600`
- `app/views/comment_inboxes/_row.html.erb` — 인라인 배지 클래스 맵을 `status_badge(..., tone:, dot: true)` 위임으로 교체(톤: pending/hold=warn, posted=success, failed=danger, 그 외 neutral — unprocessed blue→neutral, 13.1 색 토큰 정합). 행 `hover:bg-gray-50`
- `app/views/comment_inboxes/_row_actions.html.erb` — 주 버튼 `bg-gray-900→bg-indigo-600`, secondary `hover:bg-gray-50`, danger 유지(red). turbo_confirm 전부 유지
- `app/views/comment_inboxes/_pagination.html.erb` — 하단 중앙 정렬, 현재 페이지 주색 뱃지 강조, prev/next 버튼
- `app/views/comment_inboxes/_reply_area.html.erb` — 답글 카드 `rounded-lg p-2.5`(경미)
- `app/views/sessions/new.html.erb` — `shared/card` 안으로. h1 "로그인" 유지, 인풋 focus ring indigo, 버튼 `bg-indigo-600`. 안내 문구 추가 없음(문구 변경 없음 — 라벨·버튼 그대로)
- `app/views/setups/new.html.erb` — `shared/card` 안으로. 오류 상자(role=alert)·모든 문구 유지, 버튼 indigo
- `app/views/instagram_connections/show.html.erb` — `page_title("인스타그램 연결")` + 상태를 `status_badge`로 표시(톤 맵은 뷰 로컬 상수 — 헬퍼 파일은 화이트리스트 밖이라 수정 안 함). 자동 새로고침 meta 로직 유지. 미연결 안내 박스 → shared/card
- `app/views/instagram_connections/_account_info.html.erb` — shared/card(title: 계정 정보), dl 행 py-2.5, "지금 확인" secondary / "연결 해제" red 유지 + turbo_confirm 유지
- `app/views/instagram_connections/_check_result.html.erb` — shared/card, 3단계 행을 회색 카드 행으로, 검사 중 상태에 pulse 점(색+텍스트 병기 유지)
- `app/views/instagram_connections/_setup_guide.html.erb` — shared/card(title: 연결 절차), 단계 원형 `bg-blue-600→bg-indigo-600`, 링크 indigo. 문구 전부 원문 유지
- `app/views/instagram_connections/_token_form.html.erb` — shared/card, 인풋 focus indigo, 버튼 `bg-blue-600→bg-indigo-600`
- `app/views/instagram_connections/_status_notice.html.erb` — `rounded-xl` + `role="alert"` 추가(문구 유지)

테스트 파일: **갱신 불필요** — 4개 테스트 전부 문구·링크·의미 단언만 있어 마크업 단언 깨짐 0건.

## 13장 체크리스트(13.3) 자체 점검

- 12.5 색+텍스트 병기: 모든 배지는 status_badge(텍스트 포함) — 통과
- 오류색(red)은 조치 필요 상태만: failed 배지·연결 해제·인스타 삭제·status_notice error·검사 실패 문구 — 통과
- 위험 작업 확인 단계(turbo_confirm): 승인 발송·거절·직접 발송·게시물 삭제·연결 해제 전부 유지 — 통과
- 한국어 문구·탭 7종·필터 5종·페이지네이션 계약 유지 — 통과
- 뷰에서 DB 쿼리 없음(기존과 동일, @변수만 사용) — 통과

## 검증

- `RAILS_ENV=test tmp/rt.sh bin/rails test test/controllers/{comment_inboxes,instagram_connections,sessions,setups}_controller_test.rb` — **60 runs, 371 assertions, 0 failures, 0 errors** (1차 실행 시 E2 편집 중이던 dashboards 파셜로 파생 error 1건 → 재실행 전부 통과)
- `bin/rubocop`(전체) — 0 위반(ERB는 omakase 기본 제외, .rb 게이트 통과)
- 전체 테스트·zeitwerk·서버 실행 안 함(병렬 규칙)

## 주의 사항

- `_workspace/ui/ui_reference_e.md`는 존재하지 않았고 E1 기록(`_workspace/parallel/E1/03_implementation.md`)의 계약만으로 구현했다.
- 대기 중 1회 실패(error)는 E2 소유 `app/views/dashboards/_warnings.html.erb`의 편집 중 문법 오류로 파생(sessions 테스트가 root 렌더를 검사) — E3 스코프 밖, 재실행으로 확인.
