# 02_harness_sync.md — 하네스 산출물 동기화 기록 (Batch A, Phase 2)

- 일자: 2026-12-10 · 모드: 동기화(부분 수정) · 근거: 사용자 수정 요청(OpenAI → Z.ai)과 Batch A 승인(하네스 파일 표현 맞춤 포함) · 절차: `$harness` 스킬 §0·§2·§4

## 현황 감사 (수정 전)

| 항목 | 경로 | 상태 | 조치 |
|:---|:---|:---|:---|
| 규약 버전 | `HARNESS_CONVENTION.md` | v4.2.6 | §2 표현 1줄 |
| 명령어 | `.zcode/commands/` | 4종, 단일 스킬 참조 | 없음 |
| 스킬 | `.zcode/skills/` | orchestrator · git-deploy | 표현 수정 + 색인 갱신 |
| 프로필 | `.zcode/agents/` | 6개, 모델 ID 슬래시 형식 | 표현 수정 |
| 플러그인·OMP 잔재 | `.zcode/`, 루트 | 없음 | 없음 |
| 승인 게이트·병렬 규칙 | AGENTS.md·스킬·명령어 | 반영됨 | 없음 |
| 기존 산출물 | `_workspace/` | 있음 | 덮어쓰지 않음 |

## 변경 내용

- 프로필 6개: `Instagram·OpenAI` → `Instagram·Z.ai` (developer·developer-lite·tester·tester-lite 각 3줄, reviewer·reviewer-lite 각 1줄 — 계 14줄). 구조·모델·`thoughtLevel` 변경 없음
- orchestrator `SKILL.md`: 설명 1줄, 하드 룰 7, PRD 절 색인(행 범위를 PRD v0.2 기준으로 전면 갱신, 10장 표현, ACC-001~007·GEN-001~012)
- git-deploy `SKILL.md`: `OpenAI API 키` → `Z.ai API 키` 2줄
- `HARNESS_CONVENTION.md`: §2 외부 API 실호출 금지 행 1줄

## 확인

- 변경 뒤 `.zcode/agents`·`.zcode/skills`에 OpenAI 잔존 0건
- 프로필 본문 구조는 건드리지 않았으므로 재실측(모델 I/O 로그) 대상 아님 — 첫 스폰 뒤 1회 실측은 별도 수행(`00_delegation_log.md`)
- 적용 시점: 세션 시작 시 스캔되는 리소스라 새 세션에서 반영 확인 필요. 이 세션에서는 아직 어떤 프로필도 스폰 전이라 첫 스폰부터 반영될 것으로 본다

## 추가 동기화 (Phase 9, 2026-12-10)

- orchestrator `SKILL.md` PRD 절 색인 14행 갱신 — 리뷰 뒤 PRD 10.2에 응답 형식 3줄이 추가되어 10장 이후 절의 행 범위가 +3만큼 밀림. 각 행 범위의 첫 줄이 해당 제목인지 14건 모두 확인
- `AGENTS.md` 갱신 — 구현 진행 상황 표(1단계 구현 완료), 1단계 구현 요약, 병렬 배치 힌트(1단계 분해 방식·테스트 3분할·공유 파일 목록), 구현 시 확정할 사항(3단계 전제 4건), 기술 스택·코딩 컨벤션·API 컨벤션·테스트 전략에 이번 배치에서 확인한 규칙 추가, 변경 이력 2행
- 남긴 제안(하네스 규약 영역이라 이번 배치에서는 반영하지 않음): 병렬 테스트 작성 시 테스트 DB가 SQLite 단일 파일이면 동시 실행이 깨지므로, 7-P·7-S 절에 "테스트 실행은 직렬화 래퍼(`tmp/rt.sh`)로 한 번에 하나" 안내를 넣을지 검토. 같은 내용은 `AGENTS.md` 테스트 전략에 기록해 두었다

## 실측 결과(접수)

- 절약 프로필 3종(developer-lite·reviewer-lite·tester-lite) 모두 `GLM-5.3-Flash` + 지정 추론 수준(low·high·low) 반영 확인 — 상세는 `00_delegation_log.md`
