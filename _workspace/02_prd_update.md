# 02_prd_update.md — 문서 현행화 기록 (Batch D, Phase 2 — 2026-12-12)

- PRD: v0.8 → **v0.9**(1314줄 → ~1340줄) · AGENTS.md: 4단계 행 진행 중(Batch D), 200줄 유지
- 오케스트레이터 스킬 색인: PRD v0.9 행 범위로 갱신(3-S 또는 Phase 9에서 재확인)

## PRD.md — 갱신한 장

| 장 | 갱신 내용 |
|:---|:---|
| 문서 정보 | 버전 v0.9, 수정일에 4단계 화면 구현 계약 요약 |
| 7장 F7 | 구현 방식(4단계 확정) — DashboardsController#show(root)·TodayMetricsQuery(DSH-001 KST)·WarningsQuery(DSH-003 6항목)·지표→댓글함 링크(DSH-002)·auto_stopped_at 경고·60초 자동 갱신·처음 사용 안내(DSH-004) |
| 7장 F8 | 구현 방식(4단계 확정) — CommentInboxesController·InboxQuery(상태 탭 7종=8.5 조합 매핑·기간·게시글·검색·50건)·행 작업별 노출(9.3)·3단계 ReplyDeliveries 서비스 호출·turbo-confirm 확인·실패 재시도 큐잉 |
| 7장 F9 | 구현 방식(4단계 확정) — BotSettingsController(show/update)·Enable/DisableService(RPL-014 3조건 검증·이유 배열·auto_stopped_at 해제)·차단 목록 textarea·AI 모델 라디오·말투 가이드 2,000자(LRN-003) |
| 11.1 | bot_settings 열 추가 — `auto_stopped_at`(RPL-010 자동 정지 기록·봇 켜기 시 해제) |

## AGENTS.md — 갱신

- 로드맵 4단계 행 → 진행 중(Batch D)
