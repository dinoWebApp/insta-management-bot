# 테스트 보고서

## Phase 7 보강 (2026-12-13)

- 대상: 대시보드 승인 대기 함의 답글 문구 수정 통합 흐름(RPL-011·PRD 10.2)
- 파일: `test/integration/dashboard_revise_test.rb` (신규, 1 케이스)
- 시나리오: 루트(대시보드)에서 revise 폼 action·직전 문구 textarea 확인 → POST `revise_comment_inbox_path` → 303 + flash "답글 문구를 수정했습니다" → text 교체·text_history 1건(text+at 해시)·status "pending" 유지 → 대기 함 목록에 새 문구 표시
- 결과: **1 runs, 16 assertions, 0 failures, 0 errors** — RuboCop 테스트 파일 0 offenses
- 구현 버그: 없음(테스트 오류 1건 — text_history 항목이 해시 `{text:, at:}`임을 확인 후 단언 수정)
- 외부 API 실호출 없음(스텁 미필요 — revise는 Z.ai·Instagram 호출 경로 아님)
