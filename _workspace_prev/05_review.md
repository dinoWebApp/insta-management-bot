# 05_review.md — Batch A 코드 리뷰 결과

- 리뷰어: insta-management-bot-reviewer-lite · 2026-12-10 · 1차(수정 전)
- 도구 결과: Brakeman 0 경고 · RuboCop 49파일 0 위반 · Zeitwerk "All is good"

## 요약

**BLOCKER 1 / MUST 1 / SHOULD 4 / NIT 9**

## 발견 사항

### [BLOCKER] 최초 설정 화면(/setup)이 런타임에 동작하지 않음 — 운영자 계정을 만들 수 없음
- 위치: `config/routes.rb` ↔ `app/controllers/setup_controller.rb`
- 규칙: PRD F1 "최초 접속 시 관리자 계정 생성 화면", SEC-002
- 문제: `resource :setup`은 Rails 규약상 복수 컨트롤러(`setups#new`·`setups#create`)로 매핑되는데 `SetupsController`는 없고 `SetupController`만 있다. `GET /setup/new`가 `uninitialized constant SetupsController`로 실패한다. 통합 검증(S2)에 setup 흐름이 빠져 있어 누락됐다.
- 제안: 컨트롤러를 `SetupsController`로 바꾸거나 라우트에 `controller: :setup`을 명시. 수정 후 최초 설정 화면 렌더·생성·재접속 차단을 통합 테스트로 고정.

### [MUST] '검사 중' 검사 기록이 영구 정체하며 복구 수단이 없다
- 위치: `app/models/instagram_connection_check.rb`(`no_other_running_check`), `app/jobs/verify_connection_job.rb`, `config/recurring.yml`
- 규칙: PRD F2 "검사에 쓴 토큰은 … 검사가 끝나면 지운다", 10.3, "실행 중에 끊겨도 안전하게"
- 문제: 잡이 Puma 안에서 돌다가 검사 도중 재시작되면 `running` 행이 영구 남는다. 분류 밖 예외(ConnectService 저장 오류 등)도 같은 결과. → ① 새 토큰 제출이 영구 차단, ② 화면이 2초 주기 무한 새로고침, ③ 검사용 토큰이 DB에 무기한 남는다(SEC-004 위생).
- 제안: 오래된 `running` 검사를 실패로 마감하는 처리 + `no_other_running_check`를 최근 것만 차단하도록 완화.

### [SHOULD] 화면·배지가 저장된 `status`를 표시해 8.2 판정과 최대 12시간 어긋난다
- 위치: `show.html.erb`, `_status_notice.html.erb`(저장된 `connection.status` 사용), `instagram_connection.rb`(`computed_status`)
- 제안: 컨트롤러에서 `computed_status`를 계산해 화면에 넘긴다.

### [SHOULD] 토큰 만료와 봇 정지 사이 최대 12시간 공백 (설계상 한계 기록)
- 위치: `instagram_connection.rb`(`recompute_status!`)
- 내용: 정지는 재판정 시점(하루 2회)에만 걸린다. 지금 배치엔 발송 경로가 없어 사고 여지는 없다.
- 제안: 3단계(F6)에서 발송 경로가 연결의 만료·오류 상태를 직접 확인하는 가드를 반드시 둔다.

### [SHOULD] 해제와 진행 중 검사의 경합 창
- 위치: `verify_service.rb`, `connect_service.rb`, `disconnect_service.rb`
- 문제: `check.reload` 뒤 `connection.save!` 전에 해제의 `destroy_all`이 끼어들면 연결이 재생성될 수 있다.
- 제안: `ConnectService#call`을 트랜잭션으로 감싸고 안에서 검사 기록 존재·`running`을 재확인. 해제도 하나의 트랜잭션으로.

### [SHOULD] `COMMENT_FIELDS`가 PRD 10.1.1 계약의 `replies{...}` 하위 필드를 빠뜨렸다
- 위치: `app/services/instagram/client.rb`
- 제안: `replies{id,text,username,from,timestamp,like_count,hidden}` 추가.

### [NIT]
1. `clear_error!` 미사용 코드 — 삭제 또는 사용처 추가
2. `Client.refresh_token`이 `send(:request, …)`로 private 우회 — 공개 인스턴스 메서드로
3. `record_api_usage!`의 `.to_i`가 소수 비율을 잘라냄 — `.round`
4. `RefreshInstagramTokenJob`에 `discard_on ActiveRecord::RecordNotFound` 없음
5. `refreshable?`에 만료 가드 없음 — 만료된 토큰도 12시간마다 확정 실패 호출 반복
6. `recurring.yml` 크론 시간대 미명시
7. `SetupController#new`가 리다이렉트 뒤에도 계속 진행하는 구조 — 조기 반환 스타일
8. `rate_limit`의 `by`가 login_id 미제출 시 같은 버킷 — 운영자 1인이라 실질 영향 없음
9. `create_reply`가 POST 본문이 아닌 URL 쿼리로 `message`를 보냄 — 본문 전송이 URL 길이·로그 면에서 안전

## 안전 규칙 점검표

| 규칙 | 결과 | 근거 위치 |
|:--|:--|:--|
| SEC-001 | 적합 | `application_controller.rb`(기본 require_login) · skip은 `sessions_controller.rb`·`setup_controller.rb`뿐 · 공개 경로는 /up·setup·session |
| SEC-002 | 부적합(BLOCKER로 화면 실패; 우회 방어 논리는 구현됨) | `exists?` 가드 + `RecordNotUnique` rescue, `operators.singleton_key` unique |
| SEC-003 | 적합 | `sessions_controller.rb`(10회/3분, 정규화된 login_id 키 — 변형으로 키 교체 불가) |
| SEC-004 | 적합 | `encrypts` 2곳 · 뷰는 마지막 4자리만 · 로그 2곳(쿼리·키·본문 제외) · 오류 문구는 고정 안내 · `filter_parameter_logging` |
| SEC-005 | 적합 | `z_ai/client.rb` 요청 본문에 user_id 없음 |
| SEC-006 | 적합 | `graph.instagram.com` v27.0 · `api.z.ai` 공식 경로 |
| ACC-001 | 적합 | `ACCOUNT_TYPES` 판정, 연결 1행 |
| ACC-002 | 적합 | 제출→잡, 3단계 통과 후에만 ConnectService 호출 |
| ACC-003 | 적합 | `refreshable?`(24h), skipped 기록, 하루 2회 주기 |
| ACC-005 | 부분 적합 | `mark_broken!`→`recompute_status!`→`stop!` 결선 확인. 만료~다음 잡 공백은 SHOULD |
| ACC-006 | 적합 | 댓글·답글 표를 건드리지 않음 |
| ACC-007 | 적합 | 검사 실패 시 ConnectService 미호출 |
| 10.3 재시도 상한 | 적합 | 클라이언트 무재시도 · 검사 잡 총 2회 + 소진 시 실패 기록 · 갱신 잡 무재시도 |
| 8.2 판정 | 적합(화면 반영 지연은 SHOULD) | 우선순위 일치 |

기타: 10.1.1·10.2 오류 분류 표와 코드 정확 일치, 스키마 4표가 PRD 11.1과 일치, Turbo 규약(422·303) 준수, 해제 확인 대화상자 있음, 뷰에서 DB 쿼리 없음, `raw`/`html_safe` 미사용.

## 테스트 작성 권장

- SEC-001: 비로그인 GET 연결 화면·갱신·root → 로그인 화면 리다이렉트, 로그인 후 200, `/up` 200
- SEC-002: 운영자 존재 시 GET/POST `/setup` 차단, 동시 2회 POST → 1행
- SEC-003: 같은 login_id 11회 실패 → 429, 대소문자·공백 변형도 같은 키
- SEC-004: 모든 화면·로그에 토큰 원문 부재, 끝난 검사 기록의 `access_token` nil
- ACC-002: 3단계 통과 시에만 연결 생성, 단계별 실패 표시
- ACC-003: 24시간 미만 skipped, 이후 갱신 성공
- ACC-005: 갱신 code 190 → 오류 + 봇 정지, 재연결 후 봇은 꺼진 채
- ACC-007: 기존 연결 상태에서 실패 토큰 제출 → 기존 연결 불변
- 8.2: 우선순위 경계(오류+갱신 실패 동시, 만료 7일 경계)
- 오류 분류: 10.1.1·10.2 표 전 행, `finish_reason` 분기
- 멱등·경합: 재실행 안전, running 존재 시 제출 차단, 해제 뒤 늦은 검사가 연결을 재생성하지 않음, 끊긴 검사 마감
- Job: TransientError 재시도 뒤 `temporary` 실패 기록, 끝난 검사를 덮어쓰지 않음

## 처리 방침(오케스트레이터)

| 발견 | 처리 |
|:--|:--|
| BLOCKER setup 컨트롤러명 | 수정(F1): `SetupsController`로 변경 — 컨트롤러는 복수(네이밍 규칙) |
| MUST 검사 정체 | 수정(F2): 오래된 `running` 검사 마감(화면 조회 시·제출 전·운영 주기), 차단은 최근 검사만, 잡의 분류 밖 오류도 실패로 마감 |
| SHOULD 저장 상태 표시 | 수정(F2): 화면은 `computed_status` 사용 |
| SHOULD 만료~정지 공백 | 전제로 기록: 3단계 발송 경로에 연결 상태 가드 필수(AGENTS.md 반영) |
| SHOULD 해제 경합 | 수정(F2): 연결 생성·해제를 트랜잭션으로 + 안에서 재확인 |
| SHOULD `replies{...}` | 수정(F1) |
| NIT 1·2·3·5·6·7 | 수정(F1·F2) |
| NIT 4 (갱신 잡 RecordNotFound) | 미반영: 연결이 지워져도 갱신 서비스는 RecordNotFound를 던지지 않는 경로 |
| NIT 8 (rate_limit 빈 키) | 미반영: 운영자 1인 서비스, 영향 없음 |
| NIT 9 (create_reply 본문 전송) | 3단계(F6)로 이월 — 발송 구현 시 테스트와 함께 처리 |

---

# 2차 리뷰(수정분 재확인) — 2026-12-10

## 요약

**BLOCKER 0 / MUST 1 / SHOULD 0 / NIT 5** — 1차 지적의 반영분 전부 해소 확인.

- MUST 1: `test/models/bot_setting_test.rb`의 RuboCop 위반 1건(`Style/StringLiterals`) — 작성 중이던 테스트 파일. 배치 게이트(7-S)에서 해소.
- RuboCop·zeitwerk·Brakeman은 이번 재확인에서 실행하지 않음(runner·테스트 실행 금리 지시) → 7-S 게이트에서 전체 실행.

## 확인된 해소 항목

- BLOCKER setup 컨트롤러: `SetupsController`·뷰 이동, 잔여 참조 0, 조기 반환
- MUST 검사 정체: `fail_stale_running!`(토큰 비움), 화면 진입 시 마감, 잡의 rescue 체인(RecordNotFound·Deserialization → TransientError 재발생 → StandardError 보고+마감), 운영 매시 스위퍼. `stale_running`(`< 10분 전`)과 `no_other_running_check`(`>= 10분 전`)는 상보 관계
- SHOULD 4건: 지금 판정 상태(`@connection_status`, nil 안전), 해제 경합(트랜잭션+재확인), `replies{...}`, 만료~정지 공백은 전제 기록
- NIT 1·2·3·5·6·7 해소, NIT 4·8·9 미반영 수용
- 추가 수정(Z.ai 문자열 코드·WebMock 4 활성화·스텁 정규식·들여쓰기) 해소

## 남은 NIT (2차)

1. `stale?` 미사용 — 테스트·진단용 공개 메서드로 유지
2. `app/services/z_ai.rb` 주석이 `"code": 정수`로 남음 → 주석 갱신(오케스트레이터)
3. `started_at`이 NULL인 running 검사는 두 기준에서 빠짐(이론적 — `build_for_token`이 항상 설정)
4. 갱신 잡 도중 토큰 교체 시 `connection.save!`가 오래된 객체로 저장할 수 있음(창 수 초) → 3단계 연결 교체 설계 시 함께 다룸
5. `fail_unexpected`가 지워진 검사에 `fail!`를 시도하면 잡이 실패 종료(원본 오류는 이미 보고됨)

## 안전 규칙 점검표(2차, 변경분 중심)

| 규칙 | 결과 | 근거 위치 |
|:--|:--|:--|
| SEC-001·002 | 적합 | `setups_controller.rb`(skip 유지), 나머지 컨트롤러 가드 변동 없음 |
| SEC-003 | 적합(변동 없음) | `sessions_controller.rb` |
| SEC-004 | 적합 | stale 마감도 `fail!` 경유로 토큰 비움, 로그 추가 없음 |
| SEC-005·006 | 적합(변동 없음) | `z_ai/client.rb`, 엔드포인트 상수 |
| ACC-002·007 | 적합(강화) | `connect_service.rb` 트랜잭션+재확인 |
| ACC-003 | 적합 | 만료 토큰 무호출 분기 |
| ACC-005 | 적합(강화) | 만료도 `mark_broken!`으로 정지 |
| 10.3 | 적합 | rescue 체인+retry_on 상한, stale 마감 10분 상한 |
