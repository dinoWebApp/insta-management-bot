# 05_review.md — Batch R (Instagram 연결 Unified Login 전환)

- 일자: 2026-12-10 · 리뷰어: reviewer-lite(절약) · 판정: **APPROVED** (BLOCKER 0 · CRITICAL 0 · WARNING 3)
- 검증: `bin/rubocop` 0 위반(69파일) · `bin/rails zeitwerk:check` 성공 · `tmp/rt.sh bin/rails test` **178 runs, 827 assertions, 0 failures, 0 errors** · 외부 API 실호출 0건(WebMock disable_net_connect + 스텁·가짜만 사용)

## 4줄 체크리스트

- **Rule ID 정합성**: ACC-001(1행·singleton_key·계정ID 유니크, 계정 판정은 코드 10+`/account type/i` — 14장 #3 미검증 전제와 일치) · ACC-002·007(3단계 통과 토큰만 교체, 실패 토큰 무교체 — 테스트 양방향 확인) · ACC-003(recurring 3·15시 서울 2회 + '지금 확인', 갱신 API·메서드 제거) · ACC-004(무효·권한·계정유형→error, 일시·한도·기타→check_failed, 8.2 우선순위 일치) · ACC-005(봇 정지는 `recompute_status!` 한 곳 — 신규 서비스 전부 mark_broken!/recompute 경유, grep으로 타 경로 없음 확인) · SEC-004(encrypts·token_last4·log 쿼리 제외·encode_www_form 특수문자 인코딩 확인) · 10.3(클라이언트 무재시도 times:1 단언, verify 잡 attempts:2=원실행 포함 총 2회 — Rails 8.1 문구로 확인, check 잡 무재시도+enqueued 0 단언)
- **엣지케이스·에러 처리**: assigned_accounts `data` 이상(빈 배열·id 없음)→no_account 기록 확인 · 계정ID 특수문자·비정형 값은 URI::InvalidURIError/TypeError로 새나감 — verify 경로는 잡의 fail_unexpected가 temporary 마감(테스트 있음), check 경로는 잡 실패로 다음 주기 재시도(WARNING 1) · 마이그레이션 up/down 정확(down이 token_expires_at을 connected_at+60일로 채워 not null 복원, 상태값 양방향 전환) · 제거 심볼·컬럼·라우트·ko.yml 잔존 참조 grep 0건
- **기존 타입·호출부 영향**: 1-hop 호출부 전수 확인 — 컨트롤러(check 큐잉·303), 레이아웃 링크, DisconnectService(무변경, 호출부 영향 없음), recurring.yml 클래스명, ERROR_GUIDES 7종, 뷰 5종·헬퍼 문구 — 옛 만료·갱신 표현 화면 미노출 단언 테스트로 고정
- **판정**: APPROVED

## WARNING (3건 — 코드 수정 강제 아님, 후속 판단 필요)

1. **CheckConnectionService 비(非)Instagram 예외 누출** — `app/services/instagram_connections/check_connection_service.rb:26-50` · `app/jobs/check_instagram_connection_job.rb:8-13`. `attempt!`의 rescue는 `Instagram::Error, KeyError, ArgumentError`뿐이라, `data` 항목이 배열 쌍이면 TypeError, id가 비정형이면 URI::InvalidURIError(로컬 ruby로 재현 확인), `account_info`에 `username`이 없으면 RecordInvalid(`connection.update!`)가 서비스·잡 밖으로 나옴. VerifyConnectionJob의 `fail_unexpected` 대응물이 없어 주기 실행이 실패로 끝나고 `last_check_state`가 갱신되지 않음(다음 12시간 주기 자기 치유, `ensure recompute_status!`는 기존 상태 유지). 제안: 잡에 `rescue StandardError` 최후 마감(기록 후 Rails.error.report) 또는 서비스에 일반 예외 rescue 추가 — VerifyConnectionJob과 같은 패턴.
2. **계정 제한(368)의 확인 분류** — `app/services/instagram_connections/check_connection_service.rb:46`. `AccountRestrictedError`가 `Instagram::Error` 일반 분기로 떨어져 check_failed·봇 유지인데, PRD 10.1.1 오류 분류표의 계정 제한 행은 "재시도 금지, 봇 자동 정지(RPL-010)". 발송 경로(F6)가 없어 현재 런타임 영향은 없으나 3단계에서 load-bearing이 된다. 제안: check에서도 mark_broken!로 정지시키거나 PRD 8.2에 "368은 확인 시점엔 '확인 실패'"를 명시해 규칙·코드를 일치시킬 것.
3. **계정 유형 판정의 문구 의존** — `app/services/instagram.rb:10,76-81`. `/account type/i`는 PRD 10.1.1의 "account type is not business or creator"보다 넓고, 다른 문구 변형("Only professional accounts…")은 놓쳐 권한 부족 안내로 표시됨. 안내 문구 차이일 뿐 연결 거부·봇 안전성은 유지되고, 14장 #3에서 실연결 확인 예정이라 현재 조치 불요. 실연결 후 패턴 조정 권장.

## 확인 특이사항 (지적 아님)

- ACC-005 정지 결선: `recompute_status!`와 사전 검토된 `DisconnectService`뿐 — 신규 경로 전부 결선 통과 확인.
- check 성공 시 지난 error 해소 후 `status active`·봇 재가동 없음 — 8.1·8.2 계약대로(테스트 고정).
- `record_api_usage!`가 `pass!` 앞에 두어 크래시 시 검사 running 잔류 — stale sweeper(10분)가 temporary 마감, 기존 설계 그대로.
- 마이그레이션 down의 `expiring` 복원 불가(손실 전환) — 주석으로 의도 문서화됨.

## 처리 방침 (오케스트레이터, Phase 6)

| # | 경고 | 처리 | 내용 |
|:---|:---|:---|:---|
| 1 | 비(非)Instagram 예외 누출 | 수정 | `CheckConnectionService#attempt!`의 일반 예외 분기를 `rescue StandardError`로 닫아 '확인 실패'로 기록한다. 기록 전에 `connection.reload`로 실패한 `update!`가 남긴 변경값을 버린다. 잡에도 `rescue StandardError` 마감과 `Rails.error.report`를 두었다 |
| 2 | 계정 제한(368)의 확인 분류 | 수정 | 연결 확인에서도 '오류'로 기록하고 봇을 멈춘다(RPL-010). PRD F2·8.2·10.1.1·ACC-004에 명시 |
| 3 | 계정 유형 판정의 문구 의존 | 보류 | 코드 수정 없음. 판정 패턴(`/account type/i`)이 실제 오류 문구보다 넓어 안내가 '권한 부족'으로 나올 수 있다. 연결 거부·봇 안전성에는 영향이 없고, PRD 14장 #3에 따라 실연결 때 실제 문구로 조정한다 |

- 반영 뒤 시나리오 추가(T3): 368 계정 제한·응답 형태 오류·잡 마감 등. 반영 후 `bin/ci` 185 runs, 863 assertions, 0 failures, 0 errors
