# 02_prd_update.md — 문서 현행화 기록 (Batch A, Phase 2)

- 일자: 2026-12-10 · PRD v0.1 → v0.2 (수정일 행 추가) · AGENTS.md 173줄
- 외부 사양 확인 출처(2026-12-10): Instagram — 공식 문서(Business Login·Get started·IG Media·Comments·IG Comment·Replies·Rate limits·Error handling) / Z.ai — 공식 문서(Chat Completion·Structured Output·Pricing·Error Codes·Coding Plan FAQ·GLM-5.3-Flash)

## PRD.md

- 머리: 버전 v0.2, 수정일 행 추가
- 2.3(L60): OpenAI API → Z.ai API
- 7장 F1: '구현 방식(1단계 확정)' 추가 — has_secure_password·세션, 1행 제약(SEC-002), 로그인 ID 기준 시도 제한(SEC-003), 기본 로그인 요구(SEC-001), Z.ai 일반 키
- 7장 F2: '구현 방식' 추가 — 검사 잡 비동기 3단계, 검사 기록 분리, 통과한 토큰만 저장(ACC-007), 만료 시각 추정(연결+60일), 호출 한도 사용량 보관
- 7장 F4·F5: 캡션 조회 제약 주석(10.1.1·14장 #4·17장 #11 참조)
- 7장 F9: AI 모델 기본값 `gpt-6-luna` → `glm-5.3-flash`(허용 목록 3종), '구현 방식' 추가(1행 모델·범위 검증·켜기 조건은 4단계)
- 8.2: 판정 규칙 추가(우선순위 오류 > 갱신 실패 > 만료 임박 > 정상)
- 10장 머리: OpenAI → Z.ai
- 10.1: 사용 기능 문구 수정(캡션 제한), 출처 8건 추가, **10.1.1 구현 계약 신설** — v27.0·엔드포인트 7종 표·제약·호출 한도 헤더·오류 분류 표
- 10.2: **Z.ai로 재작성** — Chat Completions, JSON 모드 + 앱 검증, `content`만 사용, `finish_reason` 분기, 사고 불가(끌 수 없음), 비용 추정, 키 관리(일반 키·`user_id` 미전송), 오류 분류 표, 출처 교체
- 10.3: '재시도와 검증 수단' 추가 — 클라이언트는 재시도하지 않음, 재시도 비대상 오류 클래스 구분, webmock 차단
- 11장: **11.1 확정된 저장 구조 신설** — `operators`·`instagram_connections`·`instagram_connection_checks`·`bot_settings`
- 14장 미검증 사항: #4 게시글 캡션 조회 여부 · #5 숨김·삭제 댓글 대댓글 오류 코드 · #6 debug 엔드포인트
- 15.1: 1단계 범위에 선행 계약(Instagram·Z.ai 클라이언트, 봇 설정 데이터 모델) 표기
- 17장: #9 기본 모델 표현 교체, #11 게시글 캡션 확보 신설
- 19장: SEC-006 OpenAI → Z.ai · **ACC-007 신설**(검사 실패한 새 토큰은 기존 연결을 대체하지 않는다) · **GEN-012 신설**(재시도는 일시 오류·한도·과부하만)

## AGENTS.md

- 프로젝트 개요·시스템 구성도: OpenAI → Z.ai
- 기술 스택: 미선택 3종(인증·외부 API 클라이언트·HTTP 스텁) 확정, 시간대(Seoul)·토큰 암호화·AI 제공자(Z.ai, `ZAI_API_KEY`) 추가
- 데이터베이스: 확정 저장 구조 위치(PRD 11.1) 안내
- 핵심 규칙 표: ACC-007·GEN-012 추가
- API·라우팅·테스트 전략: OpenAI → Z.ai
- 코딩 컨벤션: **UI 퍼블리싱 — UI Bowl MCP 참고 규칙 추가**(사용자 지시)
- 변경 이력 2행 추가 · 구현 시 확정할 사항: 시간대(확정으로 이동) → 게시글 캡션 이슈로 교체

## 하네스 산출물 동기화

- `_workspace/02_harness_sync.md`에 별도 기록

## 계획 대비 설계 보강

- 연결 검사를 비동기(잡)로 실행하고 검사 결과를 표시하며, 실패한 토큰이 기존 연결을 덮어쓰지 않으려면 검사 기록이 별도 표 필요 → `instagram_connection_checks` 신설(테이블 4개로 증가, A3 소유 모델 1개 추가)
