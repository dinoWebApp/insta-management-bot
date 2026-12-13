# 플랜 — 오타 교정 사전 후처리(니더→네요·매의→맛의 등)

- 날짜: 2026-12-13 · 모드: 절약(lite) · 규모: **Standard** · 배치 이름: 오타 교정 사전
- 운영 실측(d1784c4 배포 후): ① "맛의 균형"이 "매의 균형"으로 생성 ② 학습 예시의 "~니더" 오타가 "~니더니더"로 반복 생성 — 프롬프트 지시(10.2 ⑤ 1차 soft)만으론 부족. 운영자 확인: "~니더"는 **"~네요"**로 교정.

## 설계(교정 사전 후처리 — 음식 이모지 규칙과 같은 결정적 보장)

- `GenerateReplyService`에 **TYPO_CORRECTIONS**(상수 — 오타→바름 문자열 치환) + `apply_typo_corrections(text)` 추가:
  ```ruby
  TYPO_CORRECTIONS = {
    "니더" => "네요", # 학습 예시의 "~니더" 오타(2026-12-13 운영 실측 — "~네요"가 바름, 운영자 확인)
    "매의" => "맛의"  # "맛의"의 오타(2026-12-13 운영 실측 — 맛의 균형 → 매의 균형 생성)
  }.freeze
  ```
  - `apply_typo_corrections`: TYPO_CORRECTIONS.each { |typo, correct| text = text.gsub(typo, correct) } — 결정적·멱등(치환 결과에 오타 재출현 없음 — "네요"는 "니더" 아님)
- 적용 위치·순서: restore_mentions(SEC-005) → **apply_typo_corrections** → apply_food_emoji_rule(10.2 ⑤) → 가드(GEN-006~008). 교정된 최종 문구가 가드·음식 이모지 규칙·저장·발송의 대상 — 체인 일관
- 운영 중 오타 발견 시 TYPO_CORRECTIONS에 1쌍 추가로 확장(상수 — 코드 배치 필요)

## 대상 파일·Rule ID

| 파일 | 변경 |
|:---|:---|
| `app/services/reply_generations/generate_reply_service.rb` | TYPO_CORRECTIONS·apply_typo_corrections·호출 1줄(음식 규칙 앞) |
| `test/services/reply_generations/generate_reply_service_test.rb` | 테스트 4건 |
| `PRD.md` 10.2 | 오타 교정 사전 명시(오케스트레이터) |

- Rule ID: GEN-007(가드 순서 유지)·10.2 ⑤(품질 지시 확장 — 결정적 교정). SEC-005 무관(멘션 이후)

## 단위 테스트 4건

1. 문구에 "니더"(예: "맛있니더") → "네요"로 교정 저장("맛있네요")
2. 문구에 "매의"(예: "매의 균형이 좋아요") → "맛의"로 교정 저장
3. 오타 없는 문구 → 무변경
4. 교정 + 음식 이모지 규칙 동시 적용("맛있니더 파스타❤️" → "맛있네요 파스타🍝") — 체인 순서 정합

## 파이프라인·검증

- Standard: Phase 2(PRD) → Phase 3 Developer-lite → Phase 5 Reviewer-lite → 게이트 → Phase 9(화면·JS 무변경 — 브라우저 실측 생략)
- 리스크: 치환이 문맥을 무시하는 근사(예: "니더"로 시작하는 실제 단어는 없어 안전 — "매의"는 '매의 자리' 같은 예외 가능하나 음식점 계정 맥락상 수용) — 운영 실측 오타 축적 시 상수에 추가
