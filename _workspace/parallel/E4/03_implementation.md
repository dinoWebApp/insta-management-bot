# 03_implementation.md — Batch E 파형 E4 (2026-12-12)

## 1. R-2 posting 임대 CAS (RPL-007·008·009 · PRD 12.3 멱등)

- 위치: `app/jobs/send_replies_job.rb`의 `claim!`(점유는 잡 한 곳 — 서비스는 posting만 받는다). 마이그레이션 없음(열 추가 금지 → `updated_at`을 임대 시각으로 사용).
- 상수 `POSTING_LEASE = 2.minutes` — 근거: RPL-009 재시도 간격(5분)보다 짧아야 정상 재시도 실행이 임대 경과 뒤 이어서 처리할 수 있다(5분 > 2분, 충돌 없음).
- CAS 조건: `status = 'pending' OR (status = 'posting' AND updated_at < at - 2분)` — 1행 갱신이면 점유 성공이고 갱신(`update_all(status: "posting", updated_at: at)`)이 임대 touch를 겸한다. 0행이면 다른 실행 점유 중(또는 임대 생존) → `state: :skipped`로 건너뛴다.
- 효과: 동일 posting 행의 동시 이중 POST 창 제거(R-7 흡수 — 임대가 있으면 posting 행은 소유 재시도 실행만 처리하므로 executions 기반 시각 감지(R-5) 프록시도 정확해진다). `close_posting_rows!`·`confirm_posted!`는 확인 전용 경로라 POST 없음 — 무영향.
- 검토한 정합: retry_on(5분×2)과 임대 2분 — 실제 재시도는 항상 임대 경과 후 도래. 운영 잡이 Puma 재시작으로 죽어도 임대는 2분 뒤 자동 만료(잠금이 상태를 영구 점유하지 않는다).

## 2. 회귀·변별 테스트 (`test/jobs/send_replies_job_test.rb`)

기존 13건 전부 유지(2건은 임대 정합을 위해 데이터·타이밍만 갱신):

- "일시 오류 시도 소진" — 재시도를 `perform_enqueued_jobs` 블록 대신 개별 flush + `travel 6.minutes`로 각 시도 사이를 흘려보낸다(블록 형식은 큐잉된 잡을 플러시하지 않고, 재시도가 0초 간격으로 도래하면 임대에 걸린다 — 실제 5분 간격과 동일 조건으로 흘려 결정화).
- "재시도 실행 — RPL-008" — posting 행 생성 시 `updated_at: 6.minutes.ago`(임대 경과).

신규 3건:

- R-8 변별( `remaining 재계산 변별`): 첫 행 POST 응답 블록 안에서 다른 실행이 상한의 마지막 몫을 posted로 소진 → 두 번째 행 앞 remaining 0 → break 단언. 시작 1회 계산 구 구현이라면 두 번째 행도 발송해 실패한다(POST c2 부정 단언 포함). Rule: RPL-006·12.3.
- 임대 생존 skip: `updated_at: 30.seconds.ago` posting 행 → GET·POST 0회, 상태 posting 유지. Rule: RPL-007·12.3.
- 임대 경과 재개: `updated_at: 6.minutes.ago` posting 행 → CAS 이어받아 발송·posted. Rule: RPL-008·009·12.3.

## 3. M6 — revise_text! 1ms 경합 결정화 (`test/models/instagram_reply_test.rb`)

두 번째 `revise_text!("두 번째 수정", at: at2)`로 시각 고정(내부 Time.current ↔ 단언 시점 밀리초 경계 경합 제거). "이력에 수정 시각이 기록된다"는 단언 의미 유지(RPL-011).

## 4. CSRF 켠 통합 테스트 신설 (`test/integration/csrf_protection_test.rb`, SEC-001 인접)

- setup에서 `ActionController::Base.allow_forgery_protection = true` + `show_exceptions = "true"`(422 예외 응답 매핑), teardown에서 원복. `Rails.cache.clear`로 SEC-003 카운터 격리.
- 토큰 없는 POST: 세션 생성 → 422, 답글 승인(로그인 후) → 422 + 승인 기록 없음.
- 올바른 토큰: 로그인 폼 렌더 → 토큰 제출 → root 리다이렉트(로그인 성공) → 댓글함 렌더 뒤 승인 POST → 리다이렉트 + `approved_at` 기록. 로그인 시 세션 재발급으로 토큰이 갱신되므로 POST마다 폼 렌더로 세션 토큰을 다시 읽는 헬퍼로 결정화.
- 설정 PATCH: 토큰 없으면 422, 있으면 303 + mode 저장 확인.

## 5. 검증 결과

- `RAILS_ENV=test tmp/rt.sh bin/rails test test/jobs/send_replies_job_test.rb test/models/instagram_reply_test.rb test/integration/csrf_protection_test.rb test/services/reply_deliveries` → **73 runs, 267 assertions, 0 failures** (기본 시드 + seed 777·42 재실행 모두 녹색)
- `bin/rubocop` 변경 5파일 → 0 offense
- `bin/brakeman` → 0 warnings
- 전체 스위트 1회 실행은 E1 완료 통지 후 허용(병렬 규칙) — 미실행.

## 주의 사항

- `claim!`의 posting 임대는 12건 기존 테스트 중 위 2건의 데이터(임대 경과 시각)만 건드렸고 단언은 변경 없음.
- 시험 환경에서 재시도가 실제보다 0초 간격으로 도래하는 곳(perform_enqueued_jobs 블록)은 임대에 걸린다 — 재시도 사이 travel이 필요(테스트 주석으로 기록).
- 화이트리스트 외 파일 미수정. 커밋 안 함.
