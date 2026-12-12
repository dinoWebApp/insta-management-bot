# 05_review.md — Batch E 리뷰 (잔여 과제 + 전 화면 UI 리퍼블리싱, 2026-12-12)

- 대상: 커밋되지 않은 워킹 트리 변경(베이스 `52d155c`) — 53 files, +670/−1208
- 판정: **APPROVED** (BLOCKER 0 · CRITICAL 0 · WARNING 1 · MINOR 1 · SUGGEST 1)

## 지적 목록

| # | 파일:위치 | Rule/기준 | 심각도 | 내용 |
|---|---|---|---|---|
| 1 | app/jobs/send_replies_job.rb:97-101(`claim!`) ↔ app/services/reply_deliveries/deliver_reply_service.rb:141 | RPL-008·R-5·R-2 | WARNING | 임대 touch가 시각 기반 게시 감지 창을 좁힌다. CAS가 인계 시 `updated_at: at`(인계 시각)으로 덮어쓰는데, 게시 감지 `since = reply.updated_at - POSTED_DETECT_GRACE(5분)`는 이 값을 근거로 쓴다. 정상 재시도 사슬(+5분)은 경계 포함으로 잡히지만(테스트로 확인), 실제 실행이 5분 넘게 지연돼 인계하면(예: Puma 장애 후 복구 — Solid Queue 예약 잡이 지연 실행) 첫 시도에서 응답을 잃고 실제 게시된 봇 답글을 감지하지 못한다. posting 행이므로 이후 `owner_replied?`가 봇 자신의 답글(계정주인 명의)을 "계정주인이 이미 답변"으로 판정해 `failed(target_gone)` 오마감 → 실제로는 게시된 답글이 실패로 표시되고, failed는 활성 답글이 아니므로 운영자 직접 작성(GEN-011)이 열려 방문자가 중복 답변을 받을 수 있다. 이전 코드(무조건 인계·touch 없음)는 원 클레임 시각이 창에 남아 감지됐으므로 이번 변경이 만든 후퇴다. 봇 자체는 재 POST하지 않는 방향으로 안전 실패하므로 WARNING. 수정 제안: 인계 시 임대 touch를 `updated_at` 대신 시도 시각을 보존하는 별도 근거로 옮기거나(기존 JSON 열에 클레임 시각 기록), 단기로는 지연 인계 시나리오를 문서화하고 `detect_posted_reply_id`의 `since` 하한을 행 생성 시각으로 클램프하는 방안을 3단계 잔여 과제로 명시 |
| 2 | app/helpers/application_helper.rb:24-26(`status_dot`) | 13.2(배지) | MINOR | 상태점 배경이 톤의 `bg-*-50/100` 유틸리티에 덮여 렌더되지 않는다. dot 클래스가 `bg-current` + 톤 클래스 전체(`border-green-200 bg-green-50 text-green-700` 등)를 함께 받는데, 빌드 CSS(`app/assets/builds/tailwind.css`) 순서가 `.bg-current`(14037) < `.bg-gray-100`(14129) < `.bg-green-50`(14337)로 뒤의 배경 유틸리티가 이긴다 → 4톤 모두 dot 배경 = 배지 배경색이 되어 `dot: true`를 쓰는 배지 전부(대시보드 카드 4종·승인 대기 함·댓글함 행·연결·설정)에서 상태점이 보이지 않는다. 텍스트 병기(12.5)는 유지되므로 규칙 위반은 아니고 시각 결함만. 수정 제안: dot 전용 solid 톤 상수 분리(예: success→`bg-green-600`, warn→`bg-amber-500`, danger→`bg-red-600`, neutral→`bg-gray-400`) |
| 3 | app/jobs/send_replies_job.rb:78-82(`send_targets`) | RPL-006 | SUGGEST | 임대 생존 posting 행도 `limit(cap)` 슬롯을 소비한다. 장애 복구 직후 임대 생존 행이 cap을 채우면 해당 실행은 pending을 하나도 처리하지 못하고 다음 트리거까지 미룬다(정확성 문제는 없음 — skip은 CAS로 보호). 상한 쿼리에서 `posting AND updated_at >= ?` 행을 제외하면 회복이 한 주기 빨라진다 |

## 체크리스트 결과

### SEC — 통과
- 레이아웃 교체(사이드바 전면 개편)에서 로그인 가드 변화 없음: 사이드바·모바일 내비·로그아웃이 모두 `<% if logged_in? %>` 분기 안에 있고, 로그인 전 화면은 중앙 정렬 단일 컬럼(내비·로그아웃 비노출 — SEC-001). 신규 라우트·컨트롤러 0건이라 가드 표면 증가 없음
- `button_to` method 정확: 로그아웃 `method: :delete`(=`delete "logout"` 라우트), 봇 켜기·끄기 `post`(member 라우트), 모드 전환 `method: :patch`(+`params:`), 승인·행 작업 `post` — 전부 라우트와 일치
- SEC-004 유지: `_token_form`·`_account_info`의 `masked_token(connection.token_last4)` 유지, 토큰·AI 키 비노출(설정 화면은 모델 라디오만). CSRF 신규 통합 테스트 3건(422·303·승인 기록)이 운영 조건(allow_forgery_protection=true)에서 가드를 검증

### 12.5·13장 — 통과(1 MINOR)
- 모든 상태 배지가 `status_badge`로 색+텍스트 병기. 뷰에 남은 `blue-` 클래스 0건(주색 indigo 1개 일원화), 오류색(red)은 connection_error·auto_stopped·failed·파괴 작업 버튼·오류 안내 상자에만 사용 — 13.1 규율 준수
- `_warnings` 톤 맵 6키가 `WarningsQuery` kind 6종과 1:1 일치, 미지정 kind은 amber 폴백. 버튼 라벨 동작 설명 유지("승인하고 발송"·"인스타그램에서 삭제"·"이동해서 확인")
- MINOR 1건(#2 상태점) — 12.5 자체는 텍스트로 충족

### RPL-009 정합(R-2) — 통과(1 WARNING)
- POSTING_LEASE 2분 < retry_on 5분×2 — 정상 재시도 도래 시 임대 항상 경과(충돌 없음). CAS 조건은 pending 신규 점유 + posting 임대 경과 인계를 원자 1행 UPDATE로 정확히 표현하고, 갱신이 임대 touch를 겸함. 임대 생존 행은 GET·POST 없이 skip(테스트로 부정 단언까지 확인 — 이중 POST 차단)
- RPL-007: `deliver!`가 성공 응답의 답글 id 확인 뒤에만 `mark_posted!` · RPL-008: 재시도 전 `confirm_posted!`(응답 id·시각 기반) + 시도 소진·분류 밖 오류 마감 전 재확인 — 유지
- WARNING 1건(#1 지연 인계 감지 창) — 정상 사슬은 테스트로 녹색

### DSH — 통과
- DSH-001 "지표 기준 '오늘'은 한국 시간입니다" 문구 유지 · DSH-002 지표 카드 5종이 댓글함 필터 링크(`period=today`·`status=…`) 유지 · DSH-003 경고 영역 조치 필요 항목만(원인+제목+이동 버튼, `role="alert"`) · DSH-004 3단계 안내 유지

### 8.5 표시 상태·F8 — 통과
- 탭 7종(all·pending_approval·posted·hold·skipped·failed·unprocessed) 건수 표시 유지, `@filter_params` 상태 유지(`except("page").merge`)·필터 GET 폼의 hidden `status` 유지(세션·페이지 간 필터 보존)
- 행 작업 상태별 노출(9.3) 조건문 무변경(diff로 확인) — pending(승인·수정·재생성·거절)·hold(직접 작성·재생성)·failed(재시도·재생성·직접 작성)·rejected/deleted(직접 작성·재생성)·posted(삭제) · turbo_confirm(발송·거절·직접 발송·삭제) 전부 유지
- `unprocessed` 배지 blue→neutral(13.1 일원화, 의미 변경 없음)

### 컨벤션 — 통과
- Tailwind 클래스 리터럴 유지(헬퍼·뷰 모두 문자열 리터럴 — 토큰이 소스에 존재해 빌드 누락 없음, `pl-9`·`animate-pulse`·`md:ml-60`·`has-[:checked]` 산출 확인은 3-S 기록 인용)
- 폼 필드명·button_to 경로·params 전부 무변경(설정 5필드+tone_guide+blocked_*+ai_model+mode 확인), ko.yml 불요 판단 타당(문구 변경 0건·파생 2종 강도 구분은 문구 유지)
- 테스트 갱신 4건 모두 의미 유지: bot_settings 켜기 비활성 단언(마크업 갱신 — 스위치 track+label span과 일치), 재시도 소진 테스트의 travel 분해(임대 정합에 필요 — 실제 5분 간격과 동일 조건), RPL-008 테스트의 `updated_at: 6.minutes.ago`(임대 경과 전제), M6 `at:` 고정(`revise_text!(text, at:)` 시그니처 실존 확인 — 1ms 경합 제거, RPL-011 단언 의미 유지)

## 1-hop 확인 내역

- `claim!` ↔ `DeliverReplyService#call`(posting만 수용 — claim 실패분은 잡이 skipped 처리), `confirm_posted!` 두 호출부(잡 마감·RPL-008) — 모두 정합. `retry_on` 콜백·`rescue StandardError`의 `close_posting_rows!`는 이번 diff 변경 없음(기존 판정 유지)
- `send_targets`의 `mode = 'auto' OR approved_at IS NOT NULL` ↔ `CreateManualReplyService`(즉시 `approve!` — RPL-012 행이 대상에 포함됨), `approve_reply_service`(승인 모드 한정) — 정합
- `status_badge`·`page_title`·`nav_item`·`shared/card`·`shared/badge` 호출부 43곳 스캔 — 시그니처 일치, 로그인 전 화면(sessions·setups)은 page_title 미호출(자체 제목 — 의도대로)
- `_bot_operation`의 disabled 스위치 ↔ `BotSettings::Enable/DisableService`(서버측 3조건 검사는 잡히지 않은 버튼과 무관하게 유지 — RPL-014 이중 방어)
- `_warnings` kind 맵 ↔ `Dashboards::WarningsQuery` 6종 — 일치
- `InstagramReply.approve!`(`update!(approved_at: at, updated_at: at)`)가 임대에 미치는 영향 — approve는 pending 행만 대상이라 임대 무간섭. posting 중 행을 건드리는 갱신 경로 없음(mark_*는 상태 전이) — updated_at 임대는 클레임 시각으로 안정

## 검증 결과

- `RAILS_ENV=test tmp/rt.sh bin/rails test test/controllers test/integration/csrf_protection_test.rb test/queries/dashboards test/queries/comment_inboxes test/services/bot_settings test/models/instagram_reply_test.rb test/jobs/send_replies_job_test.rb` → **175 runs, 831 assertions, 0 failures, 0 errors, 0 skips**(직접 재실행)
- 전체 게이트(620 runs 0 failures·rubocop 0·brakeman 0·zeitwerk OK·tailwindcss:build)는 오케스트레이터 결과 인용
- 정적 근거: built CSS 내 `.bg-current`/`.bg-green-50` 등 규칙 위치 비교(#2 근거), `git diff` 전체 + 변경 심볼 호출부

## 검증하지 않은 것

- 시스템 테스트(브라우저 렌더)·시각 결과물 — 정적 마크업 검토만
- #1 지연 인계 시나리오의 실동행(외부 호출 금지 — PRD 12.6) — 정적 분석과 기존 스텁 테스트로 추정한 경계 케이스
- `_workspace_prev6/`(이동된 Batch D 기록 — 리뷰 대상外), PRD 전문(13장·19장 부분 읽기만)
- 운영 환경 Solid Queue 예약 잡의 지연 실행 특성(문서 근거로만)
