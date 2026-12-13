# 플랜 — 답글 "다시 생성" 시 같은 마무리(이모지) 반복 해소

- 날짜: 2026-12-13 · 모드: 절약(lite) · 규모: **Standard** · 배치 이름: 재생성 회피 목록
- 운영 실측: 다시 생성을 눌러도 🫶 등 같은 마무리 이모지 반복(Batch F 다양성 조치 후에도 지속)

## 원인 진단(오케스트레이터 코드 확인 완료)

1. `GenerateReplyService#recent_posted_texts`(g.rs. 268-270)는 `status: "posted"`만 가져온다 — 재생성 대상의 직전 문구(보류·실패·거절 이력 행)는 프롬프트에 전달되지 않는다. AI는 매번 같은 입력(같은 말투 예시)을 받아 비슷한 마무리를 다시 생성한다.
2. GEN-008 가드(g.rs. 252)는 문자열 완전 일치만 차단 — 같은 이모지로 끝나는 비슷한 문장은 통과.
3. 근본: 말투 예시 12쌍(LRN-001 계정주인 실제 답글)에 해당 마무리 습관이 있으면 AI가 충실히 재현. 하드 차단은 말투 학습 원칙과 충돌 → **프롬프트 수준 회피 목록**이 적합.

## 변경 설계

### 1. `app/services/reply_generations/generate_reply_service.rb`

- `previous_attempt_texts(comment)` 수집(신규 private 메서드):
  - `InstagramReply.where(instagram_comment_id:)` 전 행의 `text` + 각 행 `text_history`의 `text` 항목
  - 제외: `FAILED_PLACEHOLDER_TEXT`("(생성 실패)")·빈 문장
  - 최신순 상한 `PREVIOUS_ATTEMPTS_LIMIT = 8`건, 중복 제거
  - **SEC-005: 저장 문구에는 복원된 실제 멘션이 있으므로 Prompt 섹션 조립 시 `masked()`로 마스킹·500자 절단 필수**
- `generate_for_comment`의 `Prompt.new(...)`에 `previous_attempt_texts:` 전달(프롬프트는 행 생성 전에 조립되므로 "직전까지의 시도"만 담긴다)
- `Prompt`에 `previous_attempts_section` 추가 — `## 이미 시도한 문구(다시 생성 — 같은 마무리·이모지·문장 구조로 끝나지 않게)`, 위치는 recent_posted 다음·말투 가이드 앞. 비어 있으면 생략(첫 생성·자동 경로는 이력 행이 없어 항상 생략 — `#call`은 이력 있는 댓글을 건너뛰므로 사실상 재생성 경로 전용)
- 시스템 프롬프트·가드는 그대로(이미 "같은 이모지 반복 금지" 지시 존재, GEN-008 동일 문장 최후 방어 유지)

### 2. 기각 옵션(기록)

- "마무리 이모지 동일" 하드 가드(GEN-008 확장): 계정주인의 실제 말투 습관이면 정상 답글까지 보류시킴 — LRN 원칙 충돌로 기각.
- GEN-009 가드 재시도에 직전 문구 추가: guard_feedback이 사유를 전달 중 — 최소 변경 원칙으로 유지.

## 대상 파일·Rule ID

| 파일 | 변경 |
|:---|:---|
| `app/services/reply_generations/generate_reply_service.rb` | 직전 시도 수집 + Prompt 섹션 |
| `test/services/reply_generations/generate_reply_service_test.rb` | 단위 테스트(아래) |
| `PRD.md` 10.2 답글 생성 L793(다양성·품질 지시) | 재생성 회피 목록 문서화(Phase 2) |

- Rule ID: **SEC-005**(직전 문구 멘션 마스킹 — 최우선), GEN-008(동일 문장 가드 유지), GEN-009(가드 재생성 무변경), PRD 10.2 L789–795

## 단위 테스트 계획(Developer 작성)

1. 이전 행(hold, 텍스트 "…🫶")이 있는 댓글 재생성 → 프롬프트 user에 "이미 시도한 문구" 섹션·직전 문구 포함
2. `text_history` 문구 포함, "(생성 실패)" 행 제외
3. 실제 멘션(@username) 포함 직전 문구 → 요청 프롬프트에는 `@아이디`로 마스킹(SEC-005)
4. 이력 없는 첫 생성 → 섹션 생략
5. 상한 8건·중복 제거

## 파이프라인·검증

- Standard: Phase 2(PRD 소폭) → Phase 3 Developer-lite(구현+단위 테스트, `bin/rubocop` 선통과) → Phase 4 생략 → Phase 5 Reviewer-lite(필수, SEC-005 마스킹·회피 목록 누출 없음 중점) → Phase 6(지적 시) → 게이트(오케스트레이터: `bin/rails test` 전체 회귀 + `bin/brakeman`) → Phase 9
- Tester 별도 위임 생략(단위 테스트로 충분 — 화면·발송 흐름 무변경, 프롬프트 구성만)
- 리스크: 프롬프트 길이 증가(8건×500자 상한으로 제한)·마스킹 누출(리뷰 최우선)
