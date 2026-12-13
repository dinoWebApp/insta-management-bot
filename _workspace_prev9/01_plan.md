# 01_plan.md — 운영 피드백 배치: 모바일 버튼·대시보드 수정·오타·답글 다양성 (2026-12-13)

## 요청 4건 → 작업 정의

### A. 댓글함 모바일 버튼 짜부라짐 (운영 실측 — 승인하고 발송·수정·다시 생성·거절이 글자 단위 세로 줄바꿈)
- `app/views/comment_inboxes/_row_actions.html.erb`·`_revise_form.html.erb`·`_row.html.erb`(답글 셀)의 버튼·submit에 `whitespace-nowrap` 추가 — 버튼 최소 폭을 텍스트 폭으로 보장, 테이블이 넓어지면 가로 스와이프로 처리(기존 overflow-x-auto)
- 확인: `_reply_area.html.erb`의 입력·버튼도 같은 조치

### B. 대시보드 승인 대기 함에서 바로 수정 (RPL-011)
- `app/views/dashboards/_pending_inbox.html.erb` 각 대기 행에 수정 폼 추가 — 기존 파셜 `comment_inboxes/revise_form`(comment: reply.instagram_comment·reply: reply) 재사용, 컨트롤러·라우트는 이미 존재(pending 한정 수정 — 승인 대기 행이므로 그대로 동작)
- 각 행은 `<details>`로 접어 목록이 길어지지 않게 한다

### C. 학습 오타 미복사 (운영 실측 — '입니더'가 그대로 생성됨)
- `app/services/reply_generations/generate_reply_service.rb` 시스템 프롬프트에 지시 추가: "예시·프로필의 오타·비문은 그대로 따라 쓰지 않고 맞춤법은 바르게 쓴다(높임·어투·이모지 습관은 유지)"

### D. 답글 다양성 — AI티 제거 (운영 실측 — 두 답글이 구조·이모지 거의 동일)
- 시스템 프롬프트: "같은 시작·같은 구조·같은 이모지를 반복하지 않는다. 댓글 내용·상황에 맞는 구체적 표현을 쓴다. 참조 예시를 재조합해 만들지 않고 새 문장을 쓴다"
- 사용자 프롬프트에 '## 최근 보낸 답글(비슷하게 쓰지 않기)' 섹션 신설 — 같은 게시글 최근 posted 5건(`recent_posted_texts` 재사용, Prompt에 전달하도록 시그니처 확장). GEN-008 가드는 최후 방어로 유지
- `chat_json`에 `temperature: 0.9` 전달(다양성 — ZAi::Client가 이미 지원, PRD 10.2에 기록)

## 대상 파일
generate_reply_service.rb(+Prompt) · _row_actions · _revise_form · _row(답글 셀) · _reply_area · _pending_inbox · PRD(10.2·13.4 불요) · 테스트(generate_reply_service_test·dashboards_controller_test)

## PRD 갱신 (Phase 2)
- 10.2 답글 생성: 프롬프트 구성에 '최근 보낸 답글 섹션·오타 교정 지시' 추가, temperature 0.9 명시
- 7장 F5? — 프롬프트 구성은 10.2가 단일 소스이므로 F5 불변. Rule ID 신규 불요(GEN-008·RPL-011 강화)

## 검증·위임
- Full(lite): Developer-lite(구현+단위 테스트 — 프롬프트 섹션·온도 전달·오타 지시·대시보드 수정 폼) → Reviewer-lite → Tester-lite(대시보드 수정 통합) → Phase 8 → 배포(git-deploy — 승인 시 진행)
- 게이트: bin/rubocop·bin/rails test(전체)
