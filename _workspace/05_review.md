# Phase 5 — 리뷰 기록 (Reviewer-lite)

- 판정: **CHANGES_REQUESTED** — BLOCKER 1·WARNING 1(비차단)
- **BLOCKER**: pasta ASCII 교정(/i)이 restore_mentions **뒤**에 적용돼 복원된 실제 멘션(@pasta_lover)을 @파스타_lover로 오염 → 가드 전부 통과 → 계정주인 명의 공개 발송 위험(발송 경로에 멘션 검증 없음). 파스타 전문 계정의 방문자 아이디에서 실제 나올 수 있는 케이스
- **WARNING(운영 관찰 이관)**: max_tokens 1000 + reasoning high 조합 — 사고 토큰 증가 시 finish_reason length → ResponseError → GEN-010 재시도 뒤 실패 행 → 자동 경로가 exists? 가드로 영구 건너뜀 → 운영자 개입 증가 가능. 잘린 본문이 발송되는 경로는 없음(클라이언트가 finish_reason≠stop 예외). failure_message "생성 실패: ResponseError" 빈도 관찰 후 MAX_TOKENS 상향 권고
- 통과: 학습 GenerateProfileService는 reasoning_effort 미전달(low 유지)·ScriptedZAiClient 확장과 다른 스텁(**_options) 시그니처 충돌 없음·프롬프트 3문장 기존 지시와 충돌 없음·64 runs 231 assertions 0 failures 재현

## 재리뷰 (루프 1/2) — APPROVED

- BLOCKER 해소 — 체인 재배치(apply_typo_corrections → restore_mentions → apply_food_emoji_rule)로 멘션 오염 경로 완전 제거. 교정 시점 문구에는 AI용 placeholder "@아이디"(한글)만 있어 교정 키워드 3종과 충돌 불가·교정 적용점은 전 코드베이스에서 한 곳(grep)·Regenerate 재사용 경로도 같은 체인·PRD 서술과 구현 정합·SEC-005 재확인(신규 섹션 모두 masked() 경유)
- 엣지: 길이 가드는 최종 문구 기준(GEN-007 불변)·음식 이모지 규칙이 교정 후 문구("파스타")를 보아 ASCII 음식어도 🍝 매칭 — 정합 개선·교정 멱등·가드 재시도 이중 적용 없음·회귀 테스트가 구 순서 오염을 재현해 잡음
- 스코프: 전체 diff가 3파일+하네스 산출물뿐 — 타 변경 없음·1-hop(Regenerate·Job) 계약 불변
- 재검증: 65 runs 237 assertions 0 failures·RuboCop 165 files 0 offenses(직렬)
- 이전 WARNING(max_tokens+high) — 운영 관찰 이관 유지
