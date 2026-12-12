# 03_implementation.md — F9 봇 설정 화면(Batch D 3-P)

## 변경 파일
- app/controllers/bot_settings_controller.rb (신규) — show/update/enable/disable, `params.expect`, 로그인 기본 요구(SEC-001)
- app/views/bot_settings/show.html.erb + 파셜 5개(_bot_operation·_speed_scope_form·_tone_guide_form·_blocked_lists_form·_ai_model_form·_save_button — 실제 6개) (신규)
- app/services/bot_settings.rb (네임스페이스), bot_settings/enable_service.rb, bot_settings/disable_service.rb (신규)

## permit 목록
mode · collection_interval_minutes · target_post_days · reply_validity_hours · hourly_send_limit · reply_max_length · tone_guide · ai_model · blocked_usernames · blocked_keywords
— blocked 목록은 textarea 한 줄 1건으로 받아 기존 `blocked_username_list=`·`blocked_keyword_list=` 정규화(@ 제거·소문자·중복 제거)로 저장.

## 봇 켜기 검증 이유 문구(EnableService#check_reasons — 3-S·T-SET 참조)
1. "인스타그램 연결이 정상이 아닙니다 — 연결 화면에서 확인해 주세요." (조건① 연결 computed_status == "active")
2. "Z.ai API 키가 등록되어 있지 않습니다 — 자격 증명(credentials)에 등록해 주세요." (조건② ZAi::Client.configured?)
3. "말투 학습 예시와 말투 가이드가 없습니다 — 말투 학습을 실행하거나 가이드를 작성해 주세요." (조건③ ToneExample.exists? || tone_guide.present?)

## 주의 사항(3-S)
- 라우트 요청: `resource :bot_settings` + member POST `enable`·`disable` → `bot_settings_path`(GET show), `bot_settings_path`(PATCH update), `enable_bot_settings_path`·`disable_bot_settings_path`(POST)
- EnableService에 GET용 `check_reasons`(상태 미변경)를 별도 두었다 — 뷰·show에서 이유 표시·버튼 비활성 판정용. `call`만 상태를 바꾼다.
- `auto_stopped_at` 열은 3-S 마이그레이션 대상 — EnableService는 `respond_to?(:auto_stopped_at)` 가드로 켤 때 nil 해제(열이 생기면 자동 동작). DisableService는 건드리지 않는다.
- 저장 성공 플래시: "저장했습니다. 다음 수집·생성부터 적용됩니다." / 켜기 "봇을 켰습니다." / 끄기 "봇을 껐습니다." / 켜기 실패 alert "봇을 켤 수 없습니다 — {이유들}"

## 검증
- bin/rubocop 대상 4경로 — 4 files inspected, no offenses detected
- 전체 테스트·zeitwerk·서버 기동은 병렬 규칙상 미실행(3-S/Tester 몫)

## Phase 6-3 수정 (2026-12-12 — F9 해당분)

- B1(BLOCKER): `bot_settings_controller.rb` `assign_form_attributes` — 차단 목록을 `setting_params.key?(:blocked_usernames)`·`key?(:blocked_keywords)`일 때만 반영. 섹션별 독립 폼(모드·가이드만 저장)에서 차단 목록이 `[]`로 덮여 쓰이던 소실 해소(GEN-003). 차단 섹션 폼은 두 키를 항상 제출하므로 기존 동작 유지.
- 회귀 테스트 2건 추가(예외 허용분): `test/controllers/bot_settings_controller_test.rb` — ① 모드만 PATCH → 차단 목록 유지 ② 차단 목록 포함 PATCH → 정규화 갱신.
- 검증: bot_settings 테스트 전부 통과(추가 2건 포함) · `bin/rubocop` 0 · `bin/brakeman` 0.
