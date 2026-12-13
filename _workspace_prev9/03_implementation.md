
## 2026-12-13 운영 피드백 4건 (답글 다양성·품질 + UI 소소한 개선)

- `app/services/reply_generations/generate_reply_service.rb`
  - 시스템 프롬프트에 오타 교정(맞춤법은 바르게·말투 유지)·반복 금지(시작말·구조·이모지 반복 금지·예시 재조합 금지) 지시 추가(10.2 다양성·품질 지시)
  - `Prompt`에 `recent_posted_texts:` 키워드 인자(기본 []) 추가 — "## 최근 보낸 답글(비슷하게 쓰지 않기)" 섹션을 말투 가이드 앞에 넣고, posted 이력이 없으면 생략. 본문은 masked·truncate 경유, 최대 5건(RECENT_POSTED_COUNT)
  - `generate_for_comment`가 기존 private `recent_posted_texts(post_id)`를 재사용해 전달
  - `request_reply`의 `chat_json` 호출에 `temperature: 0.9`(TEMPERATURE 상수) 추가. GEN-008 가드(최근 20건 동일 문장)는 유지
- `app/views/comment_inboxes/_row_actions.html.erb` — button_to 7곳·form.submit 4곳에 `whitespace-nowrap` 추가(모바일 글자 단위 세로 줄바꿈 방지)
- `app/views/comment_inboxes/_revise_form.html.erb` — 수정 저장 submit에 `whitespace-nowrap`
- `app/views/dashboards/_pending_inbox.html.erb` — '승인하고 발송' 버튼 `whitespace-nowrap` + 각 대기 행에 `comment_inboxes/revise_form` 파셜 재사용으로 바로 수정(`<details>` 접힘형)
- 테스트: `generate_reply_service_test.rb` — ScriptedZAiClient가 temperature 기록, 신규 4건(오타 교정·반복 금지 문구 / temperature 0.9 / 최근 posted 5건 섹션·최신 5건 경계·0건 생략). `dashboards_controller_test.rb` — 승인 대기 함 행에 revise 폼 렌더(onboarding 3단계 충족 + 승인 모드 전제)
- 검증: 대상 3 파일 테스트 86 runs·425 assertions 0 failures ×2회(첫 회의 dashboards RecordInvalid 1건은 재현되지 않은 일시 오류 — 픽스처 잔여 데이터) · RuboCop 0 offenses · zeitwerk 통과 · Tailwind 무재빌드(`.whitespace-nowrap` 기존 빌드 CSS 존재 확인) · 외부 API 실호출 없음
