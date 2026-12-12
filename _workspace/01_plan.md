# 01_plan.md — Batch D(4단계: F7 대시보드 + F8 댓글함 + F9 설정) 병렬 배치 플랜 (2026-12-12)

- 규모: Full · 병렬 배치 · 절약 모드. 화면 3종 병렬 후보(AGENTS.md 힌트) — 소유권 분리 가능해 병렬 채택
- 파형: `2(문서) → 3-P(F7 ∥ F8 ∥ F9) → 3-S(통합: routes·내비·ko.yml·마이그레이션 1개) → 7-P(테스트 3분할) → 7-S → 4 → 5 → 6? → 8 → 9`
- 완료 기준(PRD 15장): 승인 모드로 며칠 운영하며 말투 확인 — 운영자 몫(배치 후). 이 배치는 화면·액션·검증 구현까지

## 태스크·소유권 표

| 태스크 | 소유 파일(신규) | 내용 |
|:---|:---|:---|
| F7 대시보드 | `app/controllers/dashboards_controller.rb`, `app/views/dashboards/show.html.erb`+파셜, `app/queries/dashboards/today_metrics_query.rb`, `app/queries/dashboards/warnings_query.rb` | 로그인 직후 첫 화면(9.2): 경고 영역(최상단·조치 필요만 DSH-003), 봇 상태·연결 상태·호출 한도, 오늘 지표 카드 5종(한국 시간 DSH-001·클릭 시 댓글함 필터 DSH-002), 오늘 달린 댓글·생성된 답글 최신 10건, 처음 사용 안내(DSH-004 — ①연결②학습③봇 켜기), 60초 자동 갱신 |
| F8 댓글함 | `app/controllers/comment_inboxes_controller.rb`, `app/views/comment_inboxes/index.html.erb`+파셜, `app/queries/comment_inboxes/inbox_query.rb` | 최신순 목록(행: 최상위 댓글+처리 상태+답글 영역), 필터(상태 탭 7종·기간·게시글·검색), 페이지 50건, 상태별 작업 버튼(3단계 `ReplyDeliveries` 서비스 호출), 발송·삭제·거절 확인 단계, 결과 표시 |
| F9 설정 | `app/controllers/bot_settings_controller.rb`, `app/views/bot_settings/show.html.erb`(폼), `app/services/bot_settings/enable_service.rb`, `app/services/bot_settings/disable_service.rb` | F9 설정 표 전 항목 폼(9.4), 봇 켜기 3조건 검증(RPL-014·LRN-005 — 미충족 시 버튼 비활성+이유), 모드 전환(RPL-003 소급 없음), 말투 가이드 입력(LRN-003), 변경 즉시 적용 |
| 3-S 통합 | `config/routes.rb`(root → dashboards#show + 댓글함·설정 라우트), `app/views/layouts/application.html.erb`(내비 4항목 — 9.0 IA), `config/locales/ko.yml`(상태·설정 속성명·경고 문구), 마이그레이션 1개(아래), 계약 불일치 정리 | 공유 파일 전부 |

## 배치 설계 결정 (Phase 2에서 PRD에 반영)

1. **자동 정지 표시(RPL-010·9.2)**: `BotSetting.stop!`은 enabled만 끈다 — 계정 제한 자동 정지를 화면에 "자동 정지"로 표시하려면 기록이 필요 → **마이그레이션 1개**(3-S 소유): `bot_settings.auto_stopped_at`(datetime) 추가. RPL-010 결선이 기록(F6 파일 1줄 수정 — 3-S), 운영자가 봇 켜면 해제(F9 EnableService). 대시보드 경고: 자동 정지 중이면 "계정 제한으로 자동 정지" 표시
2. **오늘 지표 정의(DSH-001)**: 새 댓글=오늘 수집(created_at KST 0~24시) · 발송 완료=오늘 posted · 승인 대기·보류=현재 건수 · 실패=오늘 failed. 지표 카드 클릭 → `/comment_inbox?status=…&period=today`(DSH-002)
3. **8.5 표시 상태**(F8 필터 탭): 미처리·생성 중(생성 잡 진행 — 화면은 pending로 통합 표시)·승인 대기·발송 중·발송 완료·실패·보류·거절됨·삭제됨·계정주인이 답변·건너뜁(사유) — 탭 7종(전체/승인 대기/발송 완료/보류/건너뜀/실패/미처리)은 이 조합으로 매핑
4. **봇 켜기 3조건(RPL-014)**: 연결 `active` · `ZAi::Client.configured?` · 예시 1쌍 이상 또는 가이드 — `BotSettings::EnableService`가 검증하고 미충족 이유 배열 반환(화면 표시)
5. **root 변경**: `root "instagram_connections#show"` → `root "dashboards#show"`(연결 화면은 내비 4번째 항목으로 유지)

## UI Bowl 참조 (`_workspace/ui/ui_reference_d4.md`)

- 대시보드: [사방넷](https://uibowl.io/website/사방넷?patterns=메인&patternName=대시보드) — 지표 카드 가로 나열 + 최근 활동 리스트 / [오픈서베이](https://uibowl.io/website/오픈서베이?patterns=대시보드&patternName=NPS%20및%20VoC) — 좌측 요약·우측 리스트 2분할
- 목록: [빗썸](https://uibowl.io/website/빗썸?patterns=목록%20(PLP)&patternName=BTC%20마켓) — 상단 칩·탭 필터 + 테이블 행 / [대한항공](https://uibowl.io/website/대한항공?patterns=목록%20(PLP)&patternName=e-서식함) — 섹션 리스트
- 설정: [당근 비즈니스](https://uibowl.io/website/당근%20비즈니스?patterns=설정) — 섹션별 토글·스위치 / [네이버페이](https://uibowl.io/website/네이버페이?patterns=설정) — 섹션 구분 설정 목록
- 공통 패턴: 지표 카드 나열→클릭 이동, 상단 탭/칩 필터+테이블, 섹션 구분 설정 폼+토글. PRD 13장 색채 규율 우선

## Rule ID

DSH-001~004 · RPL-001~003·010~013(운영자 작업 UI 호출)·014 · LRN-003·005 · SEC-001 · 9.0~9.4 · 12.5(상태는 색+텍스트) — PRD v0.8 기준 행 범위는 브리핑에 기재

## 위임·테스트 계획

- 3-P: developer-lite 3개(F7∥F8∥F9) — 테스트 파일 작성 금지, 자기 파일만 린트
- 3-S: developer-lite 1개 — routes·내비·ko.yml·마이그레이션·F6 1줄(auto_stopped_at 기록)·전체 게이트
- 7-P: tester-lite 3개 — T-DASH(F7·DSH)∥T-INBOX(F8·RPL-001~003·011~013)∥T-SET(F9·RPL-014·LRN-005) + 통합(내비·root)
- 8: 테스트 환경 서버 3100 — 로그인 → 대시보드(경고·지표·안내) → 댓글함(필터·작업) → 설정(폼 저장·켜기 조건) 흐름 확인
- 리뷰: reviewer-lite 1개(통합 후 직렬 1사이클)
