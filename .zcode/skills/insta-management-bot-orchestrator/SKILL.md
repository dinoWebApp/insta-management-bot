---
name: insta-management-bot-orchestrator
description: 인스타 댓글 봇 개발 오케스트레이터. 기능 구현, 코드 수정, 리팩터링, 버그 수정, 테스트 작성, 코드 리뷰, 디버깅, 마이그레이션, Instagram·Z.ai 연동 구현과 그 후속 요청(수정·보완·개선·재실행)을 규모별(Fast/Standard/Full) 파이프라인과 병렬 배치 파이프라인으로 조율한다. 일반·절약·병렬 오케스트레이터 명령어(/insta_management_bot_orchestrator, _lite, _parallel, _parallel_lite)가 이 워크플로우를 공유한다.
---

# 인스타 댓글 봇 개발 오케스트레이터

## 이 스킬의 목적

인스타 댓글 봇(Rails 8.1 풀스택 — 인스타그램 댓글 수집 → 계정주인 말투 학습 기반 AI 답글 생성 → 발송 → 대시보드 관리) 개발 요청을 규모별(`Fast / Standard / Full`) 파이프라인과 병렬 배치 파이프라인으로 통제한다. **`Fast`(소규모)를 제외하고는 오케스트레이터가 직접 코드를 수정하지 않고** Developer/Reviewer/Tester 서브에이전트(Agent 도구)에 위임한다.

네 명령어(일반·절약·병렬 일반·병렬 절약)가 이 워크플로우를 공유한다. 모드에 따라 호출하는 서브에이전트 프로필만 다르고, 승인·보안·테스트 기준은 모드와 무관하게 동일하다.

## 하드 룰 (최우선)

1. **사용자 승인 게이트 — 모든 규모·모든 파이프라인 공통, 생략 불가.** 플랜을 요약 보고한 뒤 **`AskUserQuestion` 선택 질의(`승인 — 계속 진행` / `수정 요청` / `중단`)로 승인을 받는다. 승인 선택 전에는 어떤 서브에이전트도 호출하지 않고 코드도 수정하지 않는다.** 승인 선택 시 같은 턴에서 재승인 없이 끝까지 진행한다. 질의가 취소·닫히거나 도구를 쓸 수 없으면 텍스트로 승인을 요청하고 턴을 종료한다(`awaiting_approval` 유지). 선택 질의는 오케스트레이터만 제시하고 서브에이전트가 승인을 대신 받지 않는다.
2. **직접 구현은 `Fast`만.** `Fast`(오타·메시지·포매팅·단순 설정값·주석·테스트만 추가)만 승인 후 메인 에이전트가 직접 수정·자체 검증한다. `Standard`·`Full`·병렬은 구현·리뷰·테스트를 서브에이전트에 위임하고 오케스트레이터는 통제·기계적 검증·문서·보고만 한다.
3. **문서 선행.** API·도메인·Rule ID·스키마 변경은 구현 전에 `PRD.md`와 `AGENTS.md`에 먼저 반영한다.
4. **위임 압축 브리핑과 `PRD.md` 부분 읽기.** 파일 전문 복붙을 금지하고, 4요소를 빠짐없이 압축해 전달한다. ① 대상 파일·수정 위치 ② 적용할 Rule ID 핵심 조건과 `PRD.md` 해당 절·행 범위(`PRD.md` 전문 읽기 금지) ③ 실행할 검증 명령어 ④ 파이프라인 종류(`Standard`/`Full`/`Parallel`)와 단위 테스트 작성 여부(+ 읽을 `_workspace/` 경로·출력 파일). 이전 위임의 대화가 자동 전달된다고 가정하지 않는다.
5. **Rule ID 필수.** 비즈니스 로직의 구현·리뷰·테스트 지시에는 `PRD.md` 19장의 Rule ID를 반드시 포함·인용한다.
6. **품질 게이트·정적 검증 선행·로그 절단.** 게이트는 `bin/rubocop`(0 에러) + `bin/brakeman`(0 경고) + `bin/rails test`(통과). 빌드·린트·단위 테스트는 Developer 단계에서 먼저 통과시킨 뒤 Reviewer를 호출한다. 성공 로그 전문을 출력·기록하지 않고 통과/실패 건수와 실패 스택 핵심(30~50줄 이내)만 확인·기록한다.
7. **외부 API 실호출 금지.** Instagram·Z.ai 호출은 테스트와 하네스 검증에서 하지 않는다(`PRD.md` 12.6). 반드시 가짜 응답으로 검증하고 실제 계정 호출은 운영자가 직접 한다. 토큰·API 키 값을 산출물·로그·커밋에 적지 않는다(SEC-004).
8. **경로 불변·상태 기록.** `.zcode/progress.json`과 `_workspace/` 위치를 바꾸지 않는다. 서브에이전트 결과 수신 직후의 첫 도구 호출에서 세션 todo와 `progress.json`을 세트로 갱신한다(다음 스폰·검증·문서 작업보다 먼저). `progress.json`은 오케스트레이터만 기입한다.
9. **새 세션 전환 고정 안내.** Phase 9 완료 보고 마지막에 `.zcode/progress.json` 리셋 완료와 함께 **"다음 작업은 새 세션(⌘N)에서 시작하세요"**를 고정 문구로 출력한다.
10. **Git·시크릿.** 커밋·푸시·배포는 사용자의 명시적 요청이 있을 때만 `$insta-management-bot-git-deploy` 스킬 절차로 한다. `.env`·`config/master.key`·토큰·API 키 값을 읽어 출력하거나 커밋하지 않는다.
11. **위임 실측 — 최초 1회.** 모델 I/O 로그 실측은 최초 구성 또는 모델·`thoughtLevel` 변경 직후 1회만 수행해 `_workspace/00_delegation_log.md`에 기록하고, 정상 확인 뒤의 일상 작업에서는 생략한다.
    ```bash
    grep -o '"effort":"[a-z]*"' ~/.zcode/cli/rollout/model-io-sess_subagent_agent_*.jsonl | sort | uniq -c
    ```
    정의한 `thoughtLevel`과 다르면 frontmatter `model`이 탈락한 것이다(bare 이름 금지). 불일치 시 자동 재위임하지 않고 기록 후 최종 보고에 명시한다.

## 프로필 선택 (모드별 유일한 분기점)

| 실행 명령어 | 메인 모델 | Developer | Reviewer | Tester |
|:---|:---|:---|:---|:---|
| `/insta_management_bot_orchestrator` (일반) | GLM-5.4 | `insta-management-bot-developer` | `insta-management-bot-reviewer` | `insta-management-bot-tester` |
| `/insta_management_bot_orchestrator_lite` (절약) | GLM-5.3-Flash | `insta-management-bot-developer-lite` | `insta-management-bot-reviewer-lite` | `insta-management-bot-tester-lite` |
| `/insta_management_bot_orchestrator_parallel` (병렬·일반) | GLM-5.4 | `insta-management-bot-developer` | `insta-management-bot-reviewer` | `insta-management-bot-tester` |
| `/insta_management_bot_orchestrator_parallel_lite` (병렬·절약) | GLM-5.3-Flash | `insta-management-bot-developer-lite` | `insta-management-bot-reviewer-lite` | `insta-management-bot-tester-lite` |

## `PRD.md` 절 색인 (부분 읽기용)

행 범위는 PRD v0.8(2026-12-12) 기준이다. PRD가 수정되었을 수 있으므로 브리핑 전에 `grep -nE '^#{2,3} ' PRD.md`로 확인하고, 행 범위가 달라졌으면 새 범위를 브리핑에 쓴다.

| 장 | 내용 | 행 범위 |
|:---|:---|:---|
| 7장 F1 | 최초 설정·로그인 | L166–193 |
| 7장 F2 | 인스타그램 연결·유지 | L195–236 |
| 7장 F3 | 말투 학습 (구현 방식 L253–264) | L238–273 |
| 7장 F4 | 댓글 수집 (구현 방식 L290–315) | L275–323 |
| 7장 F5 | 답글 생성(AI) (구현 방식 L340–363) | L325–381 |
| 7장 F6 | 답글 발송·운영자 개입 (구현 방식 L394–418) | L383–429 |
| 7장 F7 | 대시보드 | L411–430 |
| 7장 F8 | 댓글함 | L432–449 |
| 7장 F9 | 설정 | L451–485 |
| 8장 | 상태 모델(봇·연결·수집·답글 상태, 처리 상태 — 8.3 수집 상태 L523–527, 8.4 답글 상태 L529–545) | L506–564 |
| 9장 | 화면 명세 (9.5 인스타그램 연결 L614–626) | L566–626 |
| 10장 | 외부 연동(Instagram · Z.ai · 연동 공통 — 10.1.1 L680–708, 프로필 생성 L722–727, 답글 생성 L729–748, 10.3 L768–785) | L628–785 |
| 11장 | 데이터 모델(개념)·무결성 원칙 — 11.1 1단계 L808–864, 11.2 2단계 L866–936, 11.3 3단계 L938–967 | L786–967 |
| 12장 | 비기능 요구사항(보안·안전성·멱등성·성능·사용성·운영성) | L969–1018 |
| 13장 | 디자인 가이드 | L955–995 |
| 14장 | 리스크 & 대응 (미검증 사항 L1078–1096) | L1062–1096 |
| 15장 | 출시 계획·로드맵 | L1098–1125 |
| 16장 | 운영 전환 전 체크리스트 | L1127–1163 |
| 17장 | 오픈 이슈 | L1165–1213 |
| 19.1 SEC | 접근·보안 (SEC-001~006) | L1154–1163 |
| 19.2 ACC | 연결 (ACC-001~007) | L1165–1175 |
| 19.3 LRN | 말투 학습 (LRN-001~009) | L1177–1189 |
| 19.4 COL | 수집 (COL-001~009) | L1191–1203 |
| 19.5 GEN | 답변 대상·생성 (GEN-001~012) | L1270–1285 |
| 19.6 RPL | 발송·개입 (RPL-001~014) | L1287–1304 |
| 19.7 DSH | 대시보드 (DSH-001~004) | L1241–1246 |

## 작업 규모 판별

판별 기준은 **하나라도 해당되면** 해당 규모다. 승인 게이트는 모든 규모에 공통이고 생략할 수 없다.

| 규모 | 판별 기준 | 실행 경로 | `_workspace/` 산출물 |
|:---|:---|:---|:---|
| **Fast (소규모)** | 오타·메시지 변경, import 정리·포매팅, 단순 설정값 변경, 주석 추가·수정, 테스트만 추가(기능 변경 없음) | Phase 1(간이) → ✋승인 → **메인 에이전트 직접 수정 + 자체 검증** (서브에이전트 스폰 생략) | 생략 (필요 시 `progress.json`만 갱신) |
| **Standard (중규모)** | 기존 로직 수정(파라미터 추가·검증 변경), 1~2개 파일의 기능 변경, 로직 오류 버그 수정 | Phase 1 → ✋승인 → Developer(변경분 단위 테스트 작성·실행 포함) → **Reviewer(필수)** → (6) → Tester(통합·엣지케이스 필요 또는 단위 테스트 부재 시 필수) → 9 | `01_plan.md` 작성 (나머지 중간 보고서는 요약·생략 가능) |
| **Full (대규모)** | 새 도메인/엔티티 생성, 새 API 엔드포인트 추가, 비즈니스 로직이 포함된 기능 구현, DB 스키마 변경(마이그레이션 필요), 3개 이상 파일 변경 | 풀 파이프라인 Phase 0 → 1 → ✋승인 → 2 → 3 → 4 → 5 → 6? → 7 → 8 → 9 | Phase별 압축 불릿 기록 |

- **Standard에서 생략되는 Phase**: 2(소폭 문서 수정이 필요할 때만), 4(변경 범위가 작아 기계적 정리 생략), 8(테스트로 충분히 검증), 9는 간략 보고로 대체. Phase 5(Reviewer)는 필수이고 이슈 발견 시 Phase 6을 실행한다.
- **복수 작업**: 하나의 요청에 **서로 독립된 작업이 여러 개** 있으면 개별 파이프라인을 순차 반복하지 않고 병렬 배치 파이프라인 진입을 검토한다. 단일 작업이거나 작업 간 의존이 있으면 위 규모 판별을 그대로 적용한다.

## Full Pipeline Phase 구조

```text
사용자 요청
  ▼
Phase 0  컨텍스트 확인 (오케스트레이터) — progress.json·_workspace 확인, resume/신규, 규모 판별, Git 사전 점검
  ▼
Phase 1  요구사항 분석 (오케스트레이터) — 관련 기능·Rule ID·절 범위 식별 → _workspace/01_plan.md
  ▼
✋ 사용자 승인 게이트 — 승인 전 어떤 에이전트도 스폰하지 않는다
  ▼
Phase 2  문서 현행화 (오케스트레이터) — 구현 전에 PRD.md·AGENTS.md 갱신 → _workspace/02_prd_update.md
  ▼
Phase 3  구현 (Developer) — 레이어 순서대로 → 소스 + _workspace/03_implementation.md
  ▼
Phase 4  코드 정리 (오케스트레이터, 기계적 검증) — 미사용 코드·린트·로딩 확인
  ▼
Phase 5  코드 리뷰 (Reviewer) → _workspace/05_review.md
  ├─ APPROVED           → Phase 7
  ├─ CRITICAL / WARNING → Phase 6 → Phase 7
  └─ BLOCKER            → Phase 6 → Phase 5 (재리뷰)
  ▼
Phase 6  수정 (Developer, 필요 시) — 리뷰 지적만 최소 수정
  ▼
Phase 7  테스트 (Tester) — 테스트 작성·자체 정리·실행 → _workspace/07_test_report.md
  ├─ 모두 통과         → Phase 8
  ├─ 실패(코드 버그)   → Phase 6
  └─ 실패(테스트 오류) → Phase 7 재실행
  ▼
Phase 8  실행 검증 (오케스트레이터) → _workspace/08_run_report.md   (실패 → Phase 6)
  ▼
Phase 9  완료 보고 (오케스트레이터) — 보고 · AGENTS.md 갱신 · progress.json 리셋 · 새 세션 안내
```

## Phase 상세

### Phase 0: 컨텍스트 확인 (오케스트레이터)

1. `.zcode/progress.json` 확인 — `currentPhase`에 값이 있으면 resume, `awaiting_approval`이면 플랜 재보고 후 승인 대기.
2. `_workspace/`가 있으면 직전 작업 산출물로 파악한다. 새 `Standard`/`Full` 작업이면 `_workspace/`를 `_workspace_prev/`로 이동하고 시작한다(이미 있으면 `_workspace_prev2/`, `_workspace_prev3/`… 순으로).
3. Git 사전 점검 — 문제가 있으면 작업 시작 전에 해결한다.
   ```bash
   git status --short
   git ls-files --others --exclude-standard
   git branch --show-current
   ```
   | 상태 | 조치 |
   |:---|:---|
   | 작업 디렉토리가 깨끗함 / 이전 `_workspace/` 변경만 있음 | 시작 가능 |
   | 소스 코드에 미커밋 변경 있음 | 사용자 확인: 커밋 후 진행 / 변경 포함 진행 / stash 후 진행 |
   | `main` 브랜치에서 직접 작업 | 확인 메시지 표시. 새 기능은 브랜치 생성 권장 |
   | 미추적 파일 다수 | 의도된 파일인지 확인 |
4. `PRD.md`에서 관련 기능(F1~F9)·Rule ID·절·행 범위, 대상 파일을 식별한다(절 색인 참조).
5. **작업 규모를 판별**하고 `progress.json`의 `pipelineType`에 기록한다.

### Phase 1: 요구사항 분석 (오케스트레이터)

- `Full`·`Standard`: `_workspace/01_plan.md`를 작성한다 — 작업 범위, 대상 파일, 관련 Rule ID 목록과 `PRD.md` 절·행 범위, PRD/AGENTS.md 수정 필요 항목, 모호점, 위임 계획(파이프라인 종류·단위 테스트 작성 여부 포함).
- `Fast`: 간이 플랜을 채팅 요약으로 대체한다(변경 파일·변경점).

### ✋ 사용자 승인 게이트

1. `progress.json`을 `"currentPhase": "awaiting_approval"`로 갱신한다(질의 직전).
2. 플랜 보고에 규모, Phase 순서, 호출 예정 에이전트와 모드 프로필, 변경 예상 파일, 관련 Rule ID, 리스크와 검증 방법을 담는다. 플랜 보고 텍스트를 모두 출력한다.
3. `AskUserQuestion` 선택 질의를 띄운다. 표준 선택지는 아래 3개이고, 도구가 자동 부착하는 "Other"는 수정 상세를 자유 텍스트로 바로 입력하는 경로다.
   - **승인 — 계속 진행** (첫 번째 위치, 설명에 "이후 재승인 없음" 명시)
   - **수정 요청** — 선택 시 수정 상세를 채팅으로 입력받는다
   - **중단**
4. **사용자의 선택이 돌아오기 전까지 서브에이전트를 호출하거나 구현을 시작하지 않는다.** 명시적 "승인"이 돌아오면 같은 턴에서 `progress.json`을 다음 Phase로 갱신하고 곧바로 진행한다.

| 사용자 응답 | 처리 |
|:---|:---|
| 승인 (선택 또는 텍스트 폴백에서 "진행"/"OK"/"승인" 등 긍정 응답) | 같은 턴에서 다음 Phase 진행. 이후 리뷰·테스트·수정 루프의 재승인은 원칙적으로 요구하지 않음 |
| 수정 요청 또는 "Other" 자유 텍스트 | 계획 수정 후 다시 보고하고 선택 질의 재제시 |
| 중단 | 진행 상태를 정리하고 종료. 미완료 작업 흔적은 삭제하지 않고 보고 |
| 질의 취소·닫힘·도구 불가 | 텍스트로 승인을 요청하고 턴 종료(`awaiting_approval` 유지) |

ZCode Plan mode는 계획 검토를 보조할 뿐, Plan mode라고 해서 승인 전 서브에이전트 호출이 자동 차단된다고 가정하지 않는다. 승인 상태가 Git에 확인되지 않으면 승인받았다고 추정하지 않는다.

### Phase 2: 문서 현행화 (오케스트레이터) — Full 필수

구현 전에 `PRD.md`(기능 명세·Rule ID·상태 모델·데이터 모델)와 `AGENTS.md`(기술 스택·로드맵)를 갱신하고 문서 버전·수정일을 바꾼다. 구현 수준에서 확정한 내용(저장 구조·상태 전이·외부 API 오류 매핑)을 이 단계에 기록하며, **"수정 사항 없음"은 허용되지 않는다.** 갱신한 장을 `_workspace/02_prd_update.md`에 압축 불릿으로 기록한다. 문서 갱신 대상 장은 이 프로젝트 기준으로 찾는다.

| 변경 유형 | PRD 갱신 대상 |
|:---|:---|
| 새 기능·동작 추가 | 7장 해당 F 절 (+화면이면 9장) · 19장 Rule ID |
| 새 Rule ID | 19장 해당 접두어의 마지막 번호 + 1 (ID 재사용 금지) |
| 상태 전이·표시 상태 변경 | 8장 |
| 외부 연동·오류 대응 변경 | 10장 |
| DB 스키마·저장 구조 확정 | 11장 |
| 설정 항목 추가·변경 | 7장 F9 설정 표 |

### Phase 3: 구현 (Developer 위임 / `Fast`는 메인 직접 수정)

- **Fast**: 승인 후 메인 에이전트가 직접 수정하고 `bin/rubocop`·관련 테스트로 자체 검증한 뒤 완료 보고.
- **Standard**: Developer 호출(4요소 브리핑, **변경분 단위 테스트 작성·실행 포함**). 정적 검증 선통과 후 결과 반환.
- **Full**: Developer 호출(4요소 브리핑, 테스트 파일은 Phase 7의 Tester 전담). 정적 검증 선통과 후 소스 + `_workspace/03_implementation.md`(압축 불릿) 반환.
- **2회 실패 시 에스컬레이션(Circuit Breaker)**: Developer가 동일 에러·막힘으로 **2회 연속 실패**하면 `BLOCKED`를 받는다. **1차로 메인 에이전트가 직접 진단해 재위임**하고, 메인이 원인을 특정하기 어렵거나(또는 절약 모드에서 메인 추론 수준이 낮을 때)에만 Reviewer에게 짧은 조언("원인 1줄 + 수정 방향")을 받아 재위임한다(최대 1회). 그래도 실패하면 사용자에게 `AskUserQuestion`으로 에스컬레이션한다.

### Phase 4: 코드 정리 (오케스트레이터 직접) — Full 필수

추론이 필요 없는 기계적 검증이므로 메인 에이전트가 직접 실행한다. **메인 소스와 테스트 소스 모두**를 대상으로 한다.

| 항목 | 방법 |
|:---|:---|
| 린트·들여쓰기(Ruby·JS·HTML·ERB 2칸, 탭 금지) | `bin/rubocop` — 0 에러. 자동 교정(`bin/rubocop -A`)은 이 Phase에서만 허용하고 교정 diff를 확인한다 |
| 미사용 코드 | RuboCop이 잡는 항목 기준으로 제거. 그 외 미사용 메서드·변수는 Developer 자체 점검과 Reviewer 확인 대상 |
| 로딩·파일명 검증 | `bin/rails zeitwerk:check` — 파일명 = 상수명 |
| 기존 테스트·부트 확인 | `bin/rails test` — 기존 테스트를 깨뜨리지 않음 |

```bash
bin/rubocop
bin/rails zeitwerk:check
bin/rails test
```

실패하면 Developer에 재위임한다(이력은 압축 전달). 테스트 코드 작성은 이 Phase에서 하지 않는다.

### Phase 5: 코드 리뷰 (Reviewer 위임) — `Standard`·`Full` 필수

Agent 도구로 Reviewer 프로필을 호출한다(읽기 전용). Reviewer는 `git diff`를 진입점으로 보되 변경 심볼의 **호출부·연관 모델·관련 Rule ID(1-hop)**까지 직접 읽어 확인한다.

- **`APPROVED`**(BLOCKER 0 + CRITICAL 0): **4줄 체크리스트** — `Rule ID 정합성` / `엣지케이스·에러 처리` / `기존 타입·호출부 영향` / `판정: APPROVED`
- **`CHANGES_REQUESTED`**: Developer가 바로 수정할 수 있도록 **지적 목록(`파일:라인`, `Rule ID`, 심각도, 수정 근거)** 첨부
  - `CRITICAL`/`WARNING` → Phase 6 수정 후 Phase 7
  - `BLOCKER` → Phase 6 수정 후 Phase 5 재리뷰 (5→6→5 루프는 최대 2회, 초과 시 사용자 중재)

`Full`은 `_workspace/05_review.md`에 기록한다.

### Phase 6: 수정 (Developer 재위임)

Reviewer 지적 사항만 최소 수정한다. 지적 목록(`_workspace/05_review.md` 또는 리뷰 응답)을 압축해 전달하고, 지적과 무관한 코드는 건드리지 않는다.

### Phase 7: 테스트 (Tester 위임) — `Full` 필수, `Standard` 조건부

- `Full`·병렬: Tester가 테스트 작성을 전담한다. 테스트 코드의 미사용 import·변수 제거는 Tester 책임이다.
- `Standard`: 통합·엣지케이스 검증이 필요하거나 Developer 단계의 단위 테스트가 부재할 때 필수이고, 단위 테스트만으로 충분하면 생략한다.
- 성공 로그 전문 대신 **통과/실패 건수와 실패 스택 핵심(30~50줄 이내)**만 확인·기록한다(`Full`은 `_workspace/07_test_report.md`).
- 전부 통과 → Phase 8(`Full`) / Phase 9(`Standard`) · 실패(코드 버그) → Phase 6 · 실패(테스트 오류) → Tester 재위임

### Phase 8: 실행 검증 (오케스트레이터 직접) — Full 필수

테스트가 통과해도 실제 구동 때 나타나는 문제(순환 참조·설정 누락 등)를 찾는 단계다.

1. 뷰·CSS·JS 변경이 있으면 자산 빌드를 확인한다(`bin/rails tailwindcss:build`).
2. **기동 전 확인**: 개발 DB에 실제 토큰·AI 키가 있거나 기동 시 외부 API를 호출하는 잡이 돌지 않는지 본다. 실호출이 예상되면 해당 잡·루틴은 실행하지 않는다(하드 룰 7).
3. 서버를 백그라운드로 띄우고 로그를 파일로 남긴다.
   ```bash
   bin/rails server -p <포트> > tmp/run_verify.log 2>&1 &
   ```
4. 시작 완료 신호를 확인한다 — 로그의 `Listening on` / `Use Ctrl-C to stop`, `curl -s -o /dev/null -w '%{http_code}' http://localhost:<포트>/up` 응답 200.
5. 오류 키워드를 검사한다 — `FATAL`, `Error`, `Exception`, `NameError`, `Uninitialized constant`, `Zeitwerk`, `RoutingException`, `ECONNREFUSED`, `timed out`.
6. WARN 로그를 분류한다. [수정 필요]가 있으면 Phase 6으로 회귀한다.
7. 서버를 종료하고 `_workspace/08_run_report.md`에 기록한다.

| WARN 분류 | 예시 | 조치 |
|:---|:---|:---|
| 허용 (Expected) | 프레임워크 자체 안내, 미구현 기능 관련 경고 | 기록만 하고 진행 |
| 수정 필요 (Fixable) | 설정 누락, 상수 로딩 실패, 라우트 불일치 | Phase 6으로 회귀 |
| 주의 (Watch) | Deprecated API, 실험적 기능 사용 | 기록, 차기 작업에서 검토 |

### Phase 9: 완료 보고 (오케스트레이터)

1. 최종 보고 — 실행 모드(일반/절약·병렬 여부)·규모(`Fast/Standard/Full`), 호출한 프로필, 변경 파일, 리뷰 판정, 테스트 통과 건수, 실행 검증(해당 시), 잔여 위험.
2. `AGENTS.md`의 구현 진행 상황을 갱신한다.
3. `.zcode/progress.json`을 리셋한다(`currentPhase: null`).
4. Git 커밋은 **사용자의 명시적 요청이 있을 때만** `$insta-management-bot-git-deploy` 스킬 절차로 수행한다. 요청이 없으면 커밋하지 않고 해당 스킬으로 진행할 수 있음을 안내한다.
5. **새 세션 전환 고정 안내**: 보고 마지막에 반드시 **"다음 작업은 새 세션(⌘N)에서 시작하세요"**를 출력한다.

## 병렬 배치 파이프라인 — `_parallel` 명령어 진입 시 우선 적용

서로 독립된 여러 작업을 한 번에 처리할 때 **구현(Phase 3-P)과 테스트 작성(Phase 7-P)만 병렬 fan-out**하고 나머지 단계는 직렬 배치로 합친다. ZCode 서브에이전트는 모두 같은 워킹 트리에서 실행되므로 스테이지 병렬만 허용한다. 순차 의존 사슬·단일 공유 파일 중심 작업·`Fast` 규모 작업에는 병렬 배치를 쓰지 않고 일반/절약 명령어를 쓴다.

**Phase 구조**: `0 → 1-P(분해·판정) → ✋승인(배치 1회) → 2(문서 현행화, 선택 태스크 전체 분량 직렬 1회) → 3-P(병렬 구현, Developer N개·상한 3) → 3-S(통합, Developer 1개) → 4 → 5 → 6? → 7-P(병렬 테스트 작성, 선택) → 7-S(배치 테스트 게이트) → 8 → 9`

**Phase 1-P — 병렬 안전 판정 3조건** (모두 충족해야 병렬 그룹. 미충족 변경은 태스크에서 빼서 통합(3-S) 작업으로 넘긴다):
1. **파일 소유권 분리** — 태스크 간 생성/수정 대상 파일이 겹치지 않는다
2. **의존 없음** — 같은 배치의 다른 태스크 산출물을 참조하지 않는다(이미 완료된 선행 작업 산출물 참조는 허용)
3. **공유 파일 비수정** — 애플리케이션 조립 파일·공유 모델/스키마·마이그레이션 체인·PRD/AGENTS·`progress.json`을 직접 수정하지 않는다. 이 프로젝트의 공유 파일: `config/routes.rb`, `db/migrate/`·`db/schema.rb`, `config/recurring.yml`, `config/locales/`, 공통 레이아웃·공유 파셜, `Gemfile`/`Gemfile.lock`, `test/test_helper.rb`·공유 fixture·공유 스텁

순차 의존 사슬에 있는 작업은 병렬 대상이 아니다. 통합 작업이 과중해지면 태스크 분해를 재조정한다. `_workspace/01_plan.md`에 태스크별 범위·파일 소유권 표·병렬/통합 분류·Rule ID를 기록한다.

**fan-out 위임 제약** (각 병렬 Developer/Tester 위임 프롬프트에 반드시 포함):

| 규칙 | 내용 |
|:---|:---|
| 소유권 화이트리스트 | 자기 태스크의 대상 파일만 생성/수정 — 목록 외 파일 수정 금지 |
| 자체 검증 스코프 제한 | 린트·테스트는 자기 파일 단위로만 실행. 전체 `bin/rails test` 금지 — 형제 태스크의 진행 중 코드로 인한 오탐 방지 |
| repo-wide 명령 금지 | `bin/rails generate migration`, 전체 테스트, 서버 기동은 통합(3-S) 완료 후에만 |
| 문서 수정 금지 | PRD/AGENTS는 Phase 2에서 이미 확정 — Developer는 코드만 |
| 테스트 파일 작성 금지 (3-P) | 병렬 배치의 테스트 작성은 Phase 7-P의 Tester 전담 — 3-P Developer는 구현 파일만 |
| 워크트리 되돌림 금지 | `git show HEAD:`·`git checkout`·`git restore`·`git stash` 등 git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다 — 미커밋 변경이 쌓인 트리에서 이전 배치의 작업을 지울 수 있다. 원본 확인은 `git diff` 읽기만, 파일 수정은 Edit/Write 도구만. 미커밋 배치가 있으면 fan-out 전에 작업 트리 백업을 권장한다 |

**Phase 2 (병렬)**: 선택된 전 태스크 분량의 문서 현행화를 한 번에 처리한다. PRD 해당 기능 절에 태스크·예상 소유 파일을 기록하고, 병렬 분해 후보는 그 시점에 확정한다.

**Phase 3-P·3-S**: 3-P는 Developer N개를 동시 스폰하고(상한 3, 초과분은 순차 추가 스폰) 완료는 도착 순서대로 수신한다. 태스크별 산출물은 `_workspace/parallel/<task-id>/03_implementation.md`에 남긴다. 태스크 완료를 수신할 때마다 `git diff`를 소유권 표와 대조하고, 위반 태스크만 재위임한다. 3-S는 Developer 1개가 직렬 처리한다 — 라우트·공유 파일 결선, 태스크 간 계약 불일치(네이밍·시그니처·스키마 중복) 정리, **마이그레이션 생성은 통합 단계에서 단 1회**.

**Phase 5 (병렬)**: 리뷰는 통합 완료된 코드베이스에서 직렬 1사이클로 진행한다(태스크별 읽기 전용 병렬 리뷰는 선택 가능).

**Phase 7-P·7-S (테스트 단계 병렬화 — 선택)**: 테스트는 **작성(7-P, 병렬 가능)**과 **게이트 실행(7-S, 직렬 1회)**으로 분리한다. 7-P는 3-S(구현 동결)와 5→6(리뷰·수정 완료) 이후에만 진행한다.
- 7-P: Tester N개 동시 스폰(상한은 3-P와 동일). ① 테스트 파일 화이트리스트 — 자기 태스크의 테스트 파일만 작성 ② 자체 검증은 자기 테스트 경로만(`bin/rails test <경로>`) — 전체 테스트 금지 ③ 테스트 코드 자체 정리를 파일 스코프로 수행 ④ 산출물 `_workspace/parallel/<task-id>/07_test_report.md`
- 공유 테스트 인프라(`test/test_helper.rb`·공유 fixture·공유 스텁)는 공유 파일이므로 병렬 작성 대상에서 제외하고 3-S 통합에서 단 1회 정의한다.
- 7-S: 오케스트레이터가 전체 `bin/rails test` + `bin/rubocop` + `bin/brakeman`을 1회 실행한다. 실패는 원인 태스크로 라우팅한다 — 테스트 오류 → 해당 태스크 Tester / 코드 버그 → 해당 태스크 Developer(범위 최소 수정). `test_helper`·공유 fixture 원인은 직렬 수정 후 전체 재실행한다.

**실패 처리**: 태스크 실패는 해당 태스크만 1회 재시도하고, 재실패하면 드롭한 뒤 완료 보고에 명시한다(나머지 태스크·통합은 계속). Phase 4/8 게이트 실패는 배치 단위 수정 루프로 처리한다.

**힌트 갱신**: `AGENTS.md`의 병렬 배치 후보 조합은 요청 구성을 돕는 힌트일 뿐이고 Phase 1-P 판정이 항상 우선한다. 힌트와 판정이 충돌하면 힌트가 낡았다는 신호이므로 완료 보고 전에 `AGENTS.md`의 힌트를 갱신한다.

## 진행 상태·산출물·작업 재개

`progress.json` 스키마:

```json
{
  "domain": "<작업 도메인 또는 배치 이름>",
  "currentPhase": "phase5_review",
  "pipelineType": "full",
  "phaseHistory": [
    {"phase": "phase1_plan", "status": "DONE"},
    {"phase": "phase3_implement", "status": "DONE"},
    {"phase": "phase5_review", "status": "IN_PROGRESS"}
  ],
  "lastUpdated": "2026-01-01T12:00:00"
}
```

- `currentPhase` 값: `phase0_context` · `phase1_plan` · `awaiting_approval` · `phase2_docs` · `phase3_implement` · `phase4_cleanup` · `phase5_review` · `phase6_fix` · `phase7_test` · `phase8_run` · `phase9_report`. 완료 후 리셋 값은 `null`.
- `pipelineType`: `fast` · `standard` · `full` · `parallel`. 병렬 배치 진행 시 `parallelTasks` 배열(`id`·`name`·`files`·`status`)을 추가하고 `currentPhase`에 `phase3_parallel` 등 -P/-S 단계를 쓴다.
- 갱신 트리거 2가지: ① 에이전트 결과 수신 직후의 첫 도구 호출 ② `progress.json`을 쓸 때 세션 todo를 함께 갱신.

`_workspace/` 산출물 — 작업 단위로 생성·교체한다:

| 파일 | Phase | 내용 |
|:---|:---|:---|
| `00_delegation_log.md` | 최초 1회 | 최초 구성·모델 변경 직후 1회 실측 기록(스폰 프로필·모델·effort·기대값 일치 여부) |
| `01_plan.md` | 1 | 작업 범위, 대상 파일, 관련 Rule ID |
| `02_prd_update.md` | 2 | 갱신한 PRD/AGENTS.md 장 목록 |
| `03_implementation.md` | 3 | 변경 파일 목록 및 요약 |
| `05_review.md` | 5 | 리뷰 상태(APPROVED/CHANGES_REQUESTED), 이슈 목록 |
| `07_test_report.md` | 7 | 테스트 통과/실패 건수, 실패 상세 |
| `08_run_report.md` | 8 | 실행 성공/실패, WARN 분류 |

병렬 배치의 태스크별 산출물은 `_workspace/parallel/<task-id>/` 아래 같은 이름으로 분리하고, 배치 수준 산출물만 `_workspace/` 직접 둔다. 파일은 모두 압축 불릿으로 쓴다.

**작업 재개**: Git clone 뒤에는 `progress.json`의 `currentPhase` 다음 Phase부터 시작한다(`awaiting_approval`이면 플랜 재보고 후 승인 대기). 기존 PC에서 새 작업이면 `_workspace/`를 `_workspace_prev/`로 옮기고 Phase 1부터. 부분 재실행은 해당 Phase만 다시 실행하고 연관 산출물만 교체한다.

## 되먹임 루프 최소화·병렬 실행 기회

| 전략 | Phase | 내용 |
|:---|:---|:---|
| 문서 선행 | 2 | PRD가 정확해야 Developer의 오구현이 줄어든다 |
| 자체 체크리스트 | 3 | Developer가 구현 직후 자체 점검해 WARNING을 사전 제거 |
| 선제 정리 | 4 | 기계적 이슈를 먼저 제거해 Reviewer가 비즈니스 로직에 집중 |
| BLOCKER 우선 리뷰 | 5 | BLOCKER 발견 즉시 리뷰 중단·보고 → 수정 → 재리뷰 |
| 수정 범위 제한 | 6 | 리뷰 지적만 최소 수정 |

Phase 5→6→5 루프는 **최대 2회**로 제한한다. 2회 초과 시 원인(PRD 모호함·Developer 이해 부족·Reviewer 과잉 지적)을 분석해 개선한다. 독립적인 작업만 병렬화한다 — 읽기 전용 조사, 도메인 단위의 독립 구현(Reviewer·Tester는 각 도메인 완료 시 투입), Reviewer 검증 중 Tester의 테스트 준비. **동일 파일을 수정하는 Developer 작업은 병렬화하지 않는다.** 공유 자원(DB·파일)을 수정하는 작업은 병렬 실행 전에 의존성을 확인한다. 다수 작업의 구조적 병렬화는 병렬 배치 파이프라인으로만 수행한다.

## 에러 핸들링

| 상황 | 대응 |
|:---|:---|
| Developer 동일 에러 2회 연속 실패 | `BLOCKED` 반환 → 1차 메인 직접 진단·재위임 → 원인 불명·절약 모드 추론 부족 시만 Reviewer 조언(원인 1줄 + 방향) → 1회 재위임, 재실패 시 `AskUserQuestion`으로 사용자 에스컬레이션 |
| 그 외 서브에이전트 실패 | 1회 재시도 → 재실패 시 해당 Phase를 건너뛰고 완료 보고에 누락 명시 |
| 비즈니스 규칙 충돌·명세 모호 | PRD 원문을 인용하고, 해석이 모호하면 사용자에게 질의 |
| 빌드·테스트 실패 | 실패 스택 핵심(30~50줄)을 수집해 오류 기반으로 Developer 수정 위임 |
| 테스트 실패 | 코드 버그인지 테스트 오류인지 분류해 다르게 분기 (7 → 6 또는 7) |
| 되먹임 루프 2회 초과 | 사용자에게 상황 보고, 루트 원인 분석 후 진행 방식 재결정 |

서브에이전트의 결과를 받으면 실제 diff·테스트 출력·보고서 파일을 오케스트레이터가 직접 확인한다.

## Phase별 완료 기준 (Definition of Done)

기준을 충족하지 못하면 다음 Phase로 넘어가지 않는다. `_workspace/` 산출물 기준은 `Full` 기준이며, `Standard`는 `01_plan.md` 작성 후 나머지 중간 보고서를 요약·생략할 수 있고 `Fast`는 중간 산출물을 생략한다.

| Phase | 완료 기준 | 검증 |
|:---|:---|:---|
| 0 | `progress.json`·`_workspace/` 파악 완료, 규모 결정 | `pipelineType`이 설정됨 |
| 1 | 범위·대상 파일·관련 Rule ID가 `01_plan.md`에 기록, PRD/AGENTS.md 수정 항목 식별 | `01_plan.md` 존재 |
| 승인 게이트 | 플랜 보고 후 선택 질의 제시, 승인 전 스폰·다음 Phase 미진행 | `currentPhase`가 `awaiting_approval` → 승인 후 다음 값 |
| 2 | PRD.md·AGENTS.md 변경이 실제 반영, 버전·날짜 갱신, `02_prd_update.md` 기록 | 변경 diff 확인 |
| 3 | 모든 레이어 구현 완료, 마이그레이션 파일 있음(해당 시), `03_implementation.md` 기록 | 소스 파일 + 구현 요약 |
| 4 | 미사용 코드 0건, 린트 에러 0건, 로딩 에러 0건 | `bin/rubocop` · `bin/rails zeitwerk:check` 종료 코드 0 |
| 5 | `05_review.md` 기록, BLOCKER 0건 | status가 `APPROVED` 또는 `CHANGES_REQUESTED`(CRITICAL/WARNING만) |
| 6 | 지적된 이슈가 모두 수정, 수정 외 변경 없음 | 수정 diff가 이슈와 1:1 대응 |
| 7 | 테스트 실패 0건·에러 0건, 테스트 코드의 미사용 코드 0건, `07_test_report.md` 기록 | `bin/rails test` 종료 코드 0 |
| 8 | 기동 완료 신호 확인, [수정 필요] WARN 0건 | 로그·`/up` 응답 200 |
| 9 | 최종 보고와 새 세션(⌘N) 전환 안내 전달, AGENTS.md 진행 상황 갱신, `progress.json` 리셋 | `currentPhase`가 `null` |
