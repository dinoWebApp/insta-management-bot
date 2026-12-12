# 03_implementation — 3-P UI 태스크 (화면 2구역: 말투 학습 카드 · 댓글 수집 상태 카드)

- 날짜: 2026-12-11 · 파이프라인: 병렬 배치 Batch B 3-P · 단위 테스트: 안 함(7-P 테스터 전담)

## 생성 파일

- `app/controllers/tone_learnings_controller.rb` — POST /tone_learning, `LearnToneJob.perform_later` 후 연결 화면으로 303 리다이렉트(LRN-006, Turbo 규약)
- `app/helpers/tone_learnings_helper.rb` — `learning_state_text` / `learning_state_class`(리터럴 클래스 상수 해시)
- `app/helpers/comment_collections_helper.rb` — `collection_status_text` / `collection_status_class`
- `app/views/tone_learnings/_card.html.erb` — 말투 학습 카드(로컬 `summary`)
- `app/views/tone_learnings/_reference_examples.html.erb` — 참조 예시 접힌 목록(로컬 `examples`)
- `app/views/comment_collections/_status_card.html.erb` — 댓글 수집 상태 카드(로컬 `status`)

## 변경 요약

- 카드 뼈대·`dl` 행·알림 상자·윤곽선 버튼 클래스는 `_account_info.html.erb`·`_status_notice.html.erb`의 문자열을 그대로 재사용(두 번째 관례 금지).
- 안내 상자는 조치가 필요한 상태에만: 학습 failed(붉은)·interrupted(amber), 10쌍 미안 LRN-004(amber), 수집 stopped(붉은)·delayed(amber). ok·idle·succeeded·never는 상자 없음(DSH-003).
- 10쌍 미만 안내: example_count 0 + 가이드 없음 → "봇을 켤 수 없습니다" 문구, 그 외 → N쌍 + 가이드 작성 안내(LRN-004).
- 학습 running 중에는 버튼 대신 중립 진행 문구(13.2), 강조(단색) 버튼 없음 — '다시 학습'만 윤곽선 보조 버튼.
- 수집 카드는 버튼 없음(4단계 대시보드가 가져감). 빈 상태 한 줄: last_success_at이 nil일 때.
- 뷰는 로컬 변수와 헬퍼만 사용, DB 쿼리 없음, 모든 출력 `<%= %>` 기본 이스케이프, Tailwind 클래스 리터럴 문자열.
- nil 시각은 `l(nil)` 대신 삼항 가드로 "—" 표시(기존 계정 정보 카드의 `.presence || "—"` 패턴과 동일 취지).

## 적용 Rule ID

LRN-004 · DSH-003 · DSH-004 · SEC-001(ApplicationController 상속 — 컨트롤러에 인증 분기 없음) · SEC-004(토큰·키 출력 없음) · PRD 12.5(색+글자 배지) · 13.1(상태색 3종만) · 13.2(진행 중 = 중립 + 진행 문구) · 13.3(시각·상태 형식 기존 화면과 일관)

## UI 참조에서 가져온 구성 (_workspace/ui/ui_reference.md)

- 항목 행 "항목명 왼쪽 / 값 오른쪽", 상태 배지는 제목 줄 오른쪽, 버튼은 오른쪽 아래, 구역에 경쟁 강조 버튼 0개, 빈 상태는 연한 회색 한 줄 문구.

## 자체 체크리스트

- [x] 파셜이 `@` 인스턴스 변수 직접 사용 안 함 — 로컬 `summary`/`status`/`examples`만
- [x] 컨트롤러 액션 10줄 이내, 잡 큐잉만, 303 리다이렉트
- [x] 상태 배지 색+텍스트, 오류색은 failed·stopped만
- [x] 2칸 들여쓰기(ERB 포함), 한국어 문구
- [x] `number_with_delimiter` 수치, nil 시각 "—"
- [x] 라우트·`config/`·형제 파일 수정 없음

## 검증 결과

- `bin/rubocop app/controllers/tone_learnings_controller.rb app/helpers/tone_learnings_helper.rb app/helpers/comment_collections_helper.rb` → 3 files inspected, no offenses
- ERB는 직접 재독으로 들여쓰기·닫는 태그·로컬 변수명 확인(브리핑상 rails/zeitwerk 실행 금지)
- 테스트·서버 기동 미실행(형제 반쪽 파일 보호 — 통합 뒤 오케스트레이터가 검증)

## 미해결 사항

- 없음. 라우트 `resource :tone_learning, only: :create`와 연결 화면 조립(`_card`·`_status_card` 렌더, `@tone_summary`·`@collection_status` 할당)은 오케스트레이터 통합 단계 몫.
- 참고: `l(nil)`은 nil을 돌려 빈 값이 되므로 명세의 "nil이면 —"을 지키려면 삼항 가드가 필요했다(적용함).
