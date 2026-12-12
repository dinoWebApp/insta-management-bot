# Batch E — 파형 E2 구현 기록 (대시보드·설정 화면 리퍼블리싱, E1 디자인 기반 적용)

## 변경 파일

- `app/views/dashboards/` — show + 8개 파셜 전부 리퍼블리싱(E1 공용품: `page_title`·`status_badge`·`shared/card` 적용)
- `app/views/bot_settings/` — show + 6개 파셜 전부 리퍼블리싱
- `test/controllers/bot_settings_controller_test.rb` — 단언 1건 갱신(아래 목록)
- `test/controllers/dashboards_controller_test.rb` — 미수정(단언 깨짐 없음)

기능·로직·문구는 변경하지 않았다(시각 계층만). button_to 경로·method·params, 폼 필드명, Turbo confirm 문구 전부 유지.

## 대시보드 섹션 구성 (위→아래, PRD 9.2)

1. 갱신 안내 문구(기존 문구 유지) — 제목 h1은 레이아웃 `page_title("대시보드")` 헤더로 이동
2. 경고 배너(`_warnings`) — kind별 톤 매핑: `connection_error`·`auto_stopped` = red(오류색, 13.1 오류색 남발 금지), `check_failed`·`collection_paused`·`ai_key_missing`·`failed_accumulated` = amber. 경고 삼각형 SVG 아이콘 + 강도별 제목 문구("즉시 조치가 필요합니다"/"조치가 필요합니다" — 기존 "조치가 필요합니다"의 강도 구분 추가, 원 메시지·이동 버튼 문구 유지) + "이동해서 확인" 버튼. `role="alert"` 유지
3. 처음 사용 안내 — blue → **indigo** 안내 상자로 통일(주색 1개 규율 13.1), 단계 번호 ①②③ 유지, 버튼 indigo 주색
4. 상태 카드 2분할(봇·연결) — `shared/card` + `status_badge(dot: true)`로 색+텍스트 병기(12.5). 연결 톤 매핑 active=success·check_failed=warn·error=danger(문구는 기존 `connection_status_text` 헬퍼 재사용). 모드 전환 버튼: 활성 = indigo 주색, 비활성 = 아웃라인(기존 bg-gray-900 대체)
5. 지표 카드 5종 — `grid grid-cols-2 md:grid-cols-5 gap-4`·수치 `text-3xl font-semibold`·라벨 `text-sm text-gray-500`·hover 시 indigo 테두리+그림자+수치 색, 카드 전체가 댓글함 필터 링크(DSH-002 유지)
6. 승인 대기 함(승인 모드만) — `shared/card`, 건수 배지 `status_badge(tone: :warn, dot: true)`, '승인하고 발송' = **indigo 주색** 버튼(기존 bg-gray-900 대체, RPL-001 문구·confirm 유지), 대기 행 hover:bg-gray-100
7. 오늘 달린 댓글·생성된 답글 2분할 — `shared/card` + 행 `hover:bg-gray-50`, 상태 표시를 `status_badge`로 통일(pending·hold=warn, posted=success, failed=danger, posting·rejected·deleted=neutral, 미처리=neutral — 문구 사전 그대로)

## 설정 화면 섹션 구성 (PRD 9.4)

- 제목은 레이아웃 `page_title("봇 설정")` 헤더, 우측에 `status_badge("켜짐" success / "꺼짐" neutral, dot)`. `max-w-3xl` 유지
- 6개 섹션 카드 분리 — `render "shared/card", title:` 사용: 봇 운영 / 속도·범위 / 말투 가이드 / 차단 목록 / AI 모델(저장 버튼은 각 폼 하단 우측, indigo)
- 봇 켜기 = 토글 스위치 UI(알약 track + 손잡이 knob): 켜짐 = green 스위치 + "끄기" 라벨(button_to POST 유지), 켜기 가능 = gray→hover indigo 스위치 + "켜기", 미충족 = **비활성 스위치(button disabled) + 회색 "켜기" 라벨**(checkbox로 바꾸면 enable·disable 액션 로직이 바뀌므로 로직 유지, 스위치 외형만 채택). 미충족 이유는 amber 안내 상자 유지
- 응답 모드·AI 모델 라디오 = 카드형 label(`has-[:checked]`로 선택 시 indigo 배경·테두리, `accent-indigo-600`) — 접근성 label은 form.radio_button + label 감싸기 유지
- 입력 요소: `rounded-lg` + `focus:border-indigo-500 focus:ring-indigo-500` 통일

## 갱신한 단언 (1건)

- `bot_settings_controller_test.rb` "켜기 조건이 미충족이면…" — `assert_match /<button[^>]*disabled[^>]*>켜기<\/button>/` → `assert_select "button[disabled]"` + `assert_match ">켜기</span>"`. 이유: 켜기 버튼을 스위치(track+knob) 마크업으로 바꾸면서 버튼 내부에 "켜기" 텍스트가 직접 들어가지 않는다(비활성 스위치 버튼 + 옆 라벨 span). 문구·의미(조건 미충족 시 켜기 불가 표시)는 동일
- 문구 변경 없음 — 새 문구 추가도 없음("조치가 필요합니다" 제목의 강도별 2종은 기존 문구에서 파생, 원 메시지 유지)

## 13.3 검수 체크리스트 자체 점검

- [x] 로그인 직후 봇 작동 여부(봇 상태 배지)와 조치 필요 항목(경고 배너)이 구별된다 — 경고가 최상단, red/amber+제목 문구
- [x] 화면마다 우선 작업이 명확 — 대시보드: 승인하고 발송(indigo 1개 주색 버튼), 설정: 섹션별 저장. 경쟁 버튼 없음
- [x] 시각·상태 형식 일관 — 모든 상태를 `status_badge`(공용 파셜)로 표시
- [x] 상태는 색+텍스트 병기 — status_badge 전부(12.5)
- [x] 빈 상태 화면 — 오늘 댓글·답글·승인 대기 빈 문구 유지
- [x] 모바일 — grid 반응형(grid-cols-2 → md:5, sm:2 분할)·flex-col 전환 유지, 상단 내비는 레이아웃(E1)
- [x] 위험 작업 확인 단계 — '승인하고 발송' turbo_confirm 유지
- [x] 토큰·AI 키 미노출 — 화면에 비밀값 없음(SEC-004)
- 13.1 색채: 주색 indigo 1개 + 상태색 green·amber·red + 중립 gray, blue 사용 제거(주색 일원화). 오류색은 connection_error·auto_stopped·실패 상태에만

## 검증 결과

- `RAILS_ENV=test tmp/rt.sh bin/rails test test/controllers/dashboards_controller_test.rb test/controllers/bot_settings_controller_test.rb` — **31 runs, 177 assertions, 0 failures, 0 errors** (중간 1회 실패: 파셜 안 상수 할당이 "dynamic constant assignment" 컴파일 오류 → 지역 변수로 교체 후 통과)
- `bin/rubocop test/controllers/dashboards_controller_test.rb test/controllers/bot_settings_controller_test.rb` — 2 files, 0 offenses
- 전체 테스트·zeitwerk·서버 기동은 병렬 규칙에 따라 실행하지 않음(3-S 통합에서 확인)

## 주의 사항

- `_warnings.html.erb`의 kind→톤/문구 매핑은 파셜 지역 변수로 두었다 — 3-S에서 `app/queries/dashboards/warnings_query.rb`의 kind 목록과 동기화 확인 권장(새 kind 추가 시 기본값 = amber로 안전하게 떨어진다)
- 봇 켜기 스위치는 실제 checkbox가 아니라 button_to(form POST enable·disable)를 스위치 모양으로 렌더한 것 — 로직 변경 금지 제약 하의 선택. 4단계 이후 checkbox 폼으로 전환하려면 컨트롤러 계약 변경이 선행되어야 한다
- Tailwind `has-[:checked]` 변형을 사용 — 빌드에서 클래스가 산출 CSS에 포함됐는지 3-S에서 `bin/rails tailwindcss:build` 후 확인 권장
