# A3a 구현 기록 — 인스타그램 연결(F2) 도메인 (병렬 Batch A, wave 2a)

## 파일 (8개 신규)
- app/models/instagram_connection.rb
- app/models/instagram_connection_check.rb
- app/services/instagram_connections/{verify,connect,refresh_token,disconnect}_service.rb
- app/jobs/verify_connection_job.rb, app/jobs/refresh_instagram_token_job.rb

## 모델 공개 메서드
- InstagramConnection: `.current`(1행·nil=연결 안 됨), `expired?`, `expiring?`, `expiry_estimated?`, `days_until_expiry`, `computed_status`, `recompute_status!`, `mark_broken!(code:, message:)`, `clear_error!`, `record_api_usage!(usage)`
- InstagramConnectionCheck: `.build_for_token(raw)`, `running?`, `finished?`, `current_step_number`, `pass_step!(n)`, `pass!`, `fail!(step_number:, error_code:)`, scope `latest`
- 토큰 암호화: `encrypts :access_token` 양쪽 모델(SEC-004). 검사 종료 시 `access_token: nil`

## 서비스 4개 (진입점 `#call`, params·request·Current 미사용)
- VerifyService: 3단계 검사(계정 정보→게시글→댓글). 멱등(끝난 검사 재실행 안 함). TransientError만 재던짐, 나머지는 check.fail! 후 nil. 실패 시 기존 연결 무변경(ACC-007). 통과 시 ConnectService→usage 기록→check.pass!
- ConnectService: 검사 통과 토큰으로 1행 연결 생성/교체. 만료 시각 = 연결 시각 + 60일 추정(PRD 14장 #6)
- RefreshTokenService: 발급·갱신 후 24시간 미경과 시 `skipped`(ACC-003). 성공 시 expires_in 반영. InvalidToken/PermissionDenied → last_refresh_state=failed + mark_broken!(ACC-005). 기타 오류는 failed 기록 후 다음 주기 재시도(10.3). ensure에서 recompute_status!
- DisconnectService: `connection.destroy!` (토큰·연결 검사 기록 제거, ACC-006 — 댓글·답글 이력은 별도 표라 보존)

## 잡 2개
- VerifyConnectionJob: retry_on TransientError wait 30초 attempts 2(총 2회), 한도 도달 시 record_transient_failure로 검사 실패 확정. discard_on DeserializationError. 인자 check_id
- RefreshInstagramTokenJob: 재시도 없음(서비스가 오류 기록). 인자 없음, 연결 없으면 무시(멱등)

## 상태 전이 근거(8.2): 오류(last_error_code·만료) > 갱신 실패 > 만료 임박(7일) > 정상 — `computed_status`
## 적용 Rule ID: ACC-001~007, SEC-004, 10.3(재시도 상한), COL 무관

## 검증
- `bin/rubocop` 대상 9파일 0 offenses, `ruby -c` 8파일 통과
- 스모크(가짜 클라이언트, 트랜잭션 롤백): 1 passed/3단계·token_wiped=true, 1 connection=active last4=0001 usage=3, 2 failed_step=1 invalid_token, 2 existing_kept=0001, 3 disconnected=true, 4 residue=00 — 잔여 데이터 없음
- 스모크 중 수정 1건: lazy 로딩에서 `Instagram::TransientError` 상수 미확정 NameError → verify_service.rb·verify_connection_job.rb 상단에 `Instagram::Error` 참조 추가(예외 클래스 파일 선적재)

## 스모크 기대치와의 차이 1건 (계약 코드 그대로의 동작)
- 브리핑 기대 `3 checks=0` vs 실제 `3 checks=1`: 2번(실패) 검사는 연결에 링크되지 않아(ACC-007 — 실패 검사는 ConnectService 미호출) `dependent: :destroy` 소속이 아니어서 해제 후에도 남음. 검사 이력 보존 관점에서 PRD상 문제 없음으로 판단 — 리뷰 시 확인 요망

## 통합 S2 넘길 메모 — 봇 정지(BotSetting) 결선 위치
1. `InstagramConnections::RefreshTokenService#call`의 InvalidToken/PermissionDenied 분기(mark_broken! 뒤)
2. `InstagramConnections::DisconnectService#call`(destroy! 뒤)
3. S2 추가 판단 지점: `InstagramConnection#mark_broken!` 호출자(수집·발송 경로에서 토큰 무효 감지 시 — ACC-005), 그리고 `VerifyService`는 신규 토큰 검사 실패라 기존 연결을 건드리지 않으므로 정지 결선 불필요
