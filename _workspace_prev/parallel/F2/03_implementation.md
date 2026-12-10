# F2 코드 리뷰 수정 완료 보고 (Developer · 절약 모드)

날짜: 2026-12-10 · 소유 파일만 수정 · git 명령·외부 API 실호출 없음

## 1. 변경 파일 목록

- `app/models/instagram_connection_check.rb`
- `app/models/instagram_connection.rb`
- `app/jobs/verify_connection_job.rb`
- `app/controllers/instagram_connections_controller.rb`
- `app/services/instagram_connections/connect_service.rb`
- `app/services/instagram_connections/disconnect_service.rb`
- `app/services/instagram_connections/refresh_token_service.rb`
- `app/views/instagram_connections/show.html.erb`
- `app/views/instagram_connections/_status_notice.html.erb`
- `config/recurring.yml`
- `_workspace/parallel/F2/03_implementation.md` (이 보고)

## 2. 변경 요약

- **수정 A-1 (모델)**: `STALE_AFTER = 10.minutes` 상수, `stale_running` 스코프, `stale?`, `fail_stale_running!` 클래스 메서드 추가. `no_other_running_check` 검증을 최근(STALE_AFTER 이내) 실행 중 검사만 맞도록 변경 — 끊긴 검사가 새 제출을 영구 막지 않는다(10.3).
- **수정 A-2**: 컨트롤러 `set_screen`에서 `InstagramConnectionCheck.fail_stale_running!` 호출(수정 B 코드에 포함).
- **수정 A-3 (잡)**: `discard_on` 2줄을 제거하고 rescue 체인으로 대체 — RecordNotFound/DeserializationError는 건너뛰고, TransientError는 재시도(retry_on 상한 유지), 분류 밖 StandardError는 `Rails.error.report` 후 검사를 temporary 실패로 마감.
- **수정 A-4 (recurring.yml)**: `refresh_instagram_token` 크론에 `Asia/Seoul` 명시, `fail_stale_connection_checks`(매시 7분, `InstagramConnectionCheck.fail_stale_running!`) 추가. 기존 `clear_solid_queue_finished_jobs` 보존.
- **수정 B (8.2 지금 판정)**: `set_screen`이 `@connection_status = @connection&.computed_status`를 넘긴다. `show.html.erb` 배지·status_notice 렌더가 `@connection_status`를 쓴다. `_status_notice.html.erb`는 `status` 지역 변수 3곳 분기로 변경, 문구·Tailwind 클래스 그대로.
- **수정 C (경합)**: `ConnectService#call` 전체를 트랜잭션으로 감싸고 첫 줄에서 검사 기록이 아직 running인지 재확인(아니면 RecordNotFound). `DisconnectService#call`의 두 삭제를 하나의 트랜잭션으로 묶음(봇 정지는 트랜잭션 밖 선행 유지).
- **수정 D (ACC-003)**: `RefreshTokenService` 정리 — `expired?`면 API 호출 없이 실패 기록 + `mark_broken!`, `refreshable?` 아니면 skipped, 그 외 갱신 시도. `ensure`에서 상태 재판정. `InstagramConnection`에서 미사용 `clear_error!` 삭제, `record_api_usage!`의 `to_i` → `round`.

## 3. 자기 검증 결과

**(1) RuboCop (소유 파일만)** — `bin/rubocop app/models/instagram_connection.rb app/models/instagram_connection_check.rb app/services/instagram_connections app/jobs/verify_connection_job.rb app/controllers/instagram_connections_controller.rb`

```
Inspecting 8 files
........
8 files inspected, no offenses detected
```

**(2) 동작 확인 (tmp/rt.sh · RAILS_ENV=test · WebMock 차단)**

```
F2 1 blocked_by_stale=false
F2 2 state=failed error=temporary token_nil=true steps=failed/skipped/skipped
F2 3 blocked_fresh=true stale=false
F2 4 stored=active computed=expiring
F2 5 refresh=failed status=error err=토큰이 만료되었습니다. 새 토큰으로 다시 연결해 주세요. bot=false
F2 6 RecordNotFound
F2 6b conn=0 checks=0
F2 7 residue conn=0 checks=0
```

브리핑 통과 기준 전부 충족. F2 5는 "갱신 API가 호출되었습니다" 예외 없이 만료 분기가 API 호출을 우회했음을 확인.

**(3) 화면 렌더 (DB 저장 없음)**

```
F2 8 bytes=7571 expiring_badge=true token_leaked=false
```

## 4. 주의 사항

- **검증 스니펫 1줄 추가**: 브리핑 (2) 스크립트의 3단계가 남긴 fresh `running` 레코드가 6단계 `late.save!`를 막아 RecordInvalid가 발생했다(스니펫 자체의 잔여 레코드 문제, 코드 결함 아님). 3단계 뒤에 `running.update_column(:state, "passed")` 한 줄을 추가해 재실행했고 이후 전부 통과. 프로덕션 코드에는 영향 없음.
- 그 외 브리핑과 다르게 구현한 부분 없음. `config/recurring.yml`의 `schedule: "0 3,15 * * * Asia/Seoul"` 문법은 Solid Queue recurring의 표기(공백 구분 시간대 접미사)를 그대로 따랐다.
