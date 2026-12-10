# 00_delegation_log.md — 위임 실측 (최초 1회)

- 실측일: 2026-12-10 · 방법: `~/.zcode/cli/rollout/model-io-sess_subagent_agent_*.jsonl`의 `"effort"`·`"model"` 값 집계 (완료 뒤 로그 파일이 삭제되어 실시간 집계값만 기록)

## Batch A 3-P wave 1 — insta-management-bot-developer-lite

| 태스크 | 기대값 | 실측값 | 일치 |
|:---|:---|:---|:---|
| A1 인증 | GLM-5.3-Flash / low | GLM-5.3-Flash / low (4건) | ✓ |
| A2 Instagram 클라이언트 | GLM-5.3-Flash / low | GLM-5.3-Flash / low (6건) | ✓ |
| A4 Z.ai 클라이언트 | GLM-5.3-Flash / low | GLM-5.3-Flash / low (5건) | ✓ |

- Developer-lite 프로필은 `model`·`thoughtLevel`이 frontmatter에 정상 반영됨. Reviewer-lite(high)·Tester-lite(low)는 해당 Phase 첫 스폰 때 같은 방법으로 1회 확인해 이 표에 추가한다.
- 이후 일상 작업에서는 반복 실측 생략.

## Batch A Phase 5 리뷰 — insta-management-bot-reviewer-lite

| 태스크 | 기대값 | 실측값 | 일치 |
|:---|:---|:---|:---|
| Batch A 코드 리뷰 1차 | GLM-5.3-Flash / high | GLM-5.3-Flash / high (1건, 실행 중 집계) | ✓ |

## Batch A Phase 7-P 테스트 — insta-management-bot-tester-lite

| 태스크 | 기대값 | 실측값 | 일치 |
|:---|:---|:---|:---|
| T-C 클라이언트 테스트 | GLM-5.3-Flash / low | GLM-5.3-Flash / low (1건, 실행 중 집계) | ✓ |
| T-DOM 도메인 모델·서비스·잡 테스트 | GLM-5.3-Flash / low | GLM-5.3-Flash / low (3건, 실행 중 집계) | ✓ |

- 프로필 6종 중 이번 배치에서 쓴 절약 프로필 3종(developer-lite·reviewer-lite·tester-lite)의 `model`·`thoughtLevel` 반영을 모두 확인했다. 이후 반복 실측 생략.
