---
description: "인스타 댓글 봇 개발 하네스 실행 — 절약 모드 (메인 GLM-5.3-Flash)"
model: "account:zai-individual-coding-plan/GLM-5.3-Flash"
skills: "insta-management-bot-orchestrator"
---

절약 모드로 작업한다. 동일한 insta-management-bot-orchestrator 스킬의 전체 규칙(`Fast/Standard/Full` 파이프라인, 승인 게이트, 토큰 효율화·에스컬레이션, 산출물 규칙)을 그대로 따른다. 승인·보안·테스트 기준은 일반 모드와 동일하게 유지한다.

승인 게이트(하드 룰): 플랜을 요약 보고한 뒤 `AskUserQuestion` 선택 질의(`승인 — 계속 진행` / `수정 요청` / `중단`)로 사용자 승인을 받는다. **사용자 승인 전 insta-management-bot-developer-lite / insta-management-bot-reviewer-lite / insta-management-bot-tester-lite 서브에이전트를 호출하지 않으며 코드도 수정하지 않는다.** 승인 선택 시 같은 턴에서 재승인 없이 진행하고, 질의가 취소·닫히거나 도구를 쓸 수 없으면 텍스트 폴백으로 승인을 요청하고 턴을 종료한다.

호출 프로필: insta-management-bot-developer-lite, insta-management-bot-reviewer-lite, insta-management-bot-tester-lite.

작업 요청: $ARGUMENTS
