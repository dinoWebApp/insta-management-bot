# Phase 5 — 리뷰 기록 (Reviewer-lite)

- 판정: **APPROVED** — BLOCKER 0 · CRITICAL 0 · WARNING 2(후속 개선 여지 — 조치 불요)
- Rule ID: RPL-011(컨트롤러는 큐잉만·RegenerateReplyService 무변경 재사용·이전 행 원 상태 이력 유지)·GEN-011(잡의 서비스가 재검증 + active 충돌 + RecordNotUnique DB 백스톱 3중 — 경합 시 전부 "새 행 없이 실패"의 안전 방향)·GEN-010(잡 retry_on 없음 — 서비스 내 1회 상한 유지)·SEC-001(require_login 유지)·SEC-004(로그 reply_id·성공·사유 라벨만 — 문구·토큰·식별자 미출력)·PRD 9.3 신설 계약 행 일치
- 엣지: 큐잉~실행 사이 pending→posting/posted 전이는 서비스 재검사가 차단(발송 개입 없음 — 역방향 안전)·더블클릭 2잡은 유니크 인덱스로 1건만 생성·reply_id 소실은 nil 가드·Solid Queue in Puma로 잡이 큐 스레드에서 돌아 **504(프록시 타임아웃)와 무관하게 완료**·Puma 재시작 유실 시에도 기존 행 무손상·재클릭 가능·AI 실패는 실패 행+사유로 사용자 피드백 확보
- 영향: REGENERABLE_STATUSES 공개 상수 참조는 EDITABLE_STATUSES와 동일 확립 패턴·::최상위 참조 zeitwerk 통과·assert_enqueued_with 기존 방식·잡 구조 VerifyConnectionJob 스타일 일관·이전 동기 버전의 스텁 교체 해프닝 코드 제거로 테스트 단순화
- WARNING 1: 건너뜁 사유(계정주인 답변·차단 등)로 잡이 무행 종료 시 화면 변화 없음 — "진행 중" 안내가 헛약속처럼 보일 여지(PRD 위반 아님) → Phase 8 브라우저 실측에서 재클릭 유도 문구 필요성 판단 권장
- WARNING 2: Puma 내 잡이 재시작으로 유실되면 로그도 없이 사라짐 — 운영 관찰 후 Solid Queue 실패 잡 모니터링(DSH-003) 백로그 검토
- 검증: 29 runs 125 assertions 0 failures·zeitwerk 통과·1-hop 직접 확인(서비스·모델 스코프·라우트·puma.rb·test.rb·기존 잡 2종)
