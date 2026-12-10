---
description: "인스타 댓글 봇 개발 하네스 실행 — 병렬 배치 절약 모드 (메인 GLM-5.3-Flash)"
model: "account:zai-individual-coding-plan/GLM-5.3-Flash"
skills: "insta-management-bot-orchestrator"
---

병렬 배치(절약) 모드로 작업한다. 동일한 insta-management-bot-orchestrator 스킬의 전체 규칙과 병렬 배치 파이프라인 규칙을 따르며, 병렬 배치 규칙이 일반 Phase 절차에 우선 적용된다. 승인·보안·테스트 기준은 일반 모드와 동일하게 유지한다.

승인 게이트(하드 룰): 사용자 승인 전 Developer/Reviewer/Tester 서브에이전트를 호출하지 않으며 코드도 수정하지 않는다. 병렬 배치 플랜(태스크 분해·파일 소유권 표·병렬/통합 분류·동시성 상한)을 보고한 뒤 `AskUserQuestion` 질의로 사용자의 태스크 선택·승인을 받는다(`multiSelect` 권장, 일반 승인 게이트의 폴백 규칙 동일 적용). 승인 선택 시 같은 턴에서 진행한다.

병렬 안전 판정(파일 소유권 분리·의존 없음·공유 파일 비수정 3조건)을 통과한 태스크만 Phase 3-P에서 동시 스폰한다(상한 기본 3).

호출 프로필: insta-management-bot-developer-lite, insta-management-bot-reviewer-lite, insta-management-bot-tester-lite.

작업 요청: $ARGUMENTS
