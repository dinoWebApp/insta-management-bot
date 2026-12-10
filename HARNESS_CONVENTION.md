# HARNESS_CONVENTION.md — 인스타 댓글 봇 하네스 적용 요약

- **적용 규약 버전**: v4.2.6 (동기화일: 2026-12-10)
- **세부 규약 원본**: `~/.zcode/skills/harness/HARNESS_CONVENTION.md` (120KB+ — 전문 읽기 금지, 필요한 절만 검색·부분 읽기)
- **핵심 규칙 위치**: 승인 게이트·규모별 파이프라인(`Fast/Standard/Full`)·병렬 제약·Circuit Breaker·로그 절단은 `.zcode/skills/insta-management-bot-orchestrator/SKILL.md` 본문에 직접 인라인되어 있다.
- **도메인 단일 소스**: `PRD.md` (브리핑이 지정한 절·행 범위만 부분 읽기) · **구조 기준**: `ARCHITECTURE_CONVENTION.md` (v1.2.0)

## 1. 채택 구성

| 구성 요소 | 적용 내용 |
|:---|:---|
| 진입 명령어 (4종) | `/insta_management_bot_orchestrator`(일반 · 메인 `GLM-5.4`) · `/insta_management_bot_orchestrator_lite`(절약 · 메인 `GLM-5.3-Flash`) · `/insta_management_bot_orchestrator_parallel`(병렬·일반 · 메인 `GLM-5.4`) · `/insta_management_bot_orchestrator_parallel_lite`(병렬·절약 · 메인 `GLM-5.3-Flash`) — 모두 `insta-management-bot-orchestrator` 단일 스킬 공유 |
| 서브에이전트 (6종) | `insta-management-bot-developer` (`GLM-5.3-Flash/high`) · `-reviewer` (`GLM-5.4/high`, 읽기 전용) · `-tester` (`GLM-5.3-Flash/high`) · `-developer-lite` (`GLM-5.3-Flash/low`) · `-reviewer-lite` (`GLM-5.3-Flash/high`, 읽기 전용) · `-tester-lite` (`GLM-5.3-Flash/low`) |
| 스킬 (2종) | `insta-management-bot-orchestrator`(필수 워크플로우) · `insta-management-bot-git-deploy`(참조 — 커밋·푸시·배포의 명시적 요청 시). 그 외 참조 스킬은 프로젝트 고유 패턴이 생길 때 온디맨드로 추가한다 |
| 병렬 배치 (§6.14) | 채택 — Phase 3-P(구현)·7-P(테스트 작성)만 fan-out, 문서·통합·게이트·리뷰는 직렬. 3-P Developer는 테스트 파일 작성 금지·워크트리 되돌림 금지 |
| 모델 ID 형식 | 모든 `model`은 `account:zai-individual-coding-plan/<modelId>` 슬래시 형식 — bare 이름은 `model`·`thoughtLevel`이 조용히 탈락한다 |
| 상태·산출물 | `.zcode/progress.json` · `_workspace/` (병렬 시 `_workspace/parallel/<task-id>/`) |
| 플러그인·OMP | 미사용 — 워크스페이스 리소스 `.zcode/{commands,skills,agents}`만 사용 |

## 2. 프로젝트 예외 규칙

| 항목 | 적용 규칙 |
|:---|:---|
| 품질 게이트 & CI | 로컬 게이트는 `bin/rubocop`(0 에러) + `bin/brakeman`(0 경고) + `bin/rails test`(통과). GitHub CI(`scan_ruby`, `scan_js`) 실패 예방을 위해 푸시 전에 `bin/bundler-audit`·`bin/importmap audit`도 실행하고, 커밋 직전에는 `bin/ci`로 전체를 1회 실행한다 |
| `bin/brakeman` 최신 버전 검사 | 스크립트에 `--ensure-latest`가 포함되어 있다. 설치된 Brakeman이 최신이 아니면 검사를 중단하고 종료 코드 5로 끝난다 — 취약점이 아니므로 `bundle update brakeman` 뒤 재실행한다 |
| PRD 장 구조 | 규약 §3 표준(기능 4장·규칙 7장·에러 8장)과 장 번호가 다르다 — 기능 F1~F9 = 7장 · 상태 모델 = 8장 · 화면 = 9장 · 외부 연동 = 10장 · 데이터 모델 = 11장 · Rule ID = 19장. 문서 현행화(Phase 2)는 이 매핑으로 대상 장을 갱신하고, 새 Rule ID는 해당 접두어의 마지막 번호 + 1로 추가한다 |
| 외부 API 실호출 금지 | Instagram·Z.ai 호출은 테스트와 하네스 검증에서 하지 않는다(PRD 12.6). 스텁·가짜 응답으로만 검증하고 실제 계정 호출은 운영자가 직접 한다. Reviewer도 임시 재현 테스트로 실호출하지 않는다 |
| Phase 8 실행 검증 | 로그 리다이렉트가 쉬운 단일 프로세스 `bin/rails server -p <포트>`를 백그라운드로 띄우고 `/up`(Rails 헬스체크) 응답과 부트 로그로 확인한다(`bin/dev`는 foreman으로 2개 프로세스를 띄운다). 기동 전에 개발 DB에 실제 토큰·AI 키가 있거나 기동 시 외부 API를 호출하는 잡이 돌지 않는지 확인한다 |
| 컨텍스트 경량화 | `AGENTS.md`는 150~200줄 이내 인덱스로 유지한다. 모든 서브에이전트는 `PRD.md` 전문 읽기 금지(브리핑 지정 절·행 범위만 부분 읽기). Phase 9 완료 보고 마지막에 `"다음 작업은 새 세션(⌘N)에서 시작하세요"`를 고정 출력한다 |
| `effort` 실측 | 최초 구성·모델 변경 직후 1회만 모델 I/O 로그로 실측해 `_workspace/00_delegation_log.md`에 기록하고 이후 일상 작업에서는 생략한다. 이미 스폰된 적 있는 프로필 유형의 변경은 새 세션부터 반영된다 |
