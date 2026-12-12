# 07_test_report.md — Batch C(3단계: F5 답글 생성 + F6 발송) 테스트 결과 (2026-12-12, Phase 6 수정 뒤 최종)

## 전체 게이트(7-S — 직렬 최종)

| 항목 | 결과 |
|:---|:---|
| `bin/rails test` | **503 runs · 2,216 assertions · 0 failures · 0 errors · 0 skips**(2단계 종료 시점 382 runs·1,813 assertions → +121개) |
| `bin/rubocop` | 141 files inspected, no offenses |
| `bin/rails zeitwerk:check` | All is good! |
| `bin/brakeman` | No warnings found |

영역별(합계 503): 신규 — models/instagram_reply 15 · queries/reply_generations 5 · queries/reply_deliveries 4 · services/reply_generations 34 · services/reply_deliveries 27 · jobs(generate 3 · send 12 · collect +3) · client +9 · 기존 382 유지.

## 병렬 테스트 3분할 (7-P — tester-lite 3명, 실행은 `tmp/rt.sh` 직렬)

| 태스크 | 파일 | 규모 | 비고 |
|:---|:---|:---|:---|
| T-C 기반 | `test/models/instagram_reply_test.rb`(15), `test/services/instagram/client_test.rb`(+9) | 50 runs · 119 assertions | 상수·전이·키워드 전용 회귀·GEN-011 부분 유니크·실패 분류 매핑·직전 확인 GET |
| T-G 생성 | `test/queries/reply_generations/*`(5), `test/services/reply_generations/*`(34), `test/jobs/generate_replies_job_test.rb`(3) | 47 runs · 146 assertions | **앱 코드 버그 2건 발견** → Phase 6 수정 뒤 전부 통과 |
| T-D 발송 | `test/services/reply_deliveries/*`(27), `test/queries/reply_deliveries/*`(4), `test/jobs/send_replies_job_test.rb`(12), `collect_comments_job_test.rb`(+3) | 50 runs · 167 assertions | 실패 3건은 테스트 오류(GEN-011 행 구조·retry_on 큐잉 의미) — 코드 버그 없음 |

- 세 테스터 모두 테스트마다 Rule ID 주석, 외부 API 실호출 0건(WebMock·가짜 클라이언트 주입 — `ScriptedZAiClient` 응답 큐형 등)
- 공유 스텁 수정 없음 — 부족 지점은 테스트 파일 내 WebMock 직접 스텁(T-C 네트워크 오류 1케이스)·prepend 기록 모듈(T-D의 sleep 검증)

## 테스트가 찾은 코드 버그 → Phase 6 수정

| 버그 | 발견 | 수정 |
|:---|:---|:---|
| `generate_reply_service.rb` — `revise_text!(text, @now)` 위치 인자 호출 → **가드 재생성(GEN-009) 흐름 전부 ArgumentError**(2단계 교훈의 재발 — 린트·zeitwerk에 안 잡힘) | T-G (5테스트) | `at: @now` 키워드로 수정 + 동일 유형 전수 재점검(추가 없음) |
| `generate_reply_service.rb` — `InstagramReply.exists?` 가드가 **비활성 이력 행(보류·실패·거절) 댓글의 '다시 생성'까지 차단** → 새 pending 행이 절대 생성되지 않음(RPL-011 위반) | T-G (4테스트) | 가드 이원화 — 자동 경로는 행 존재 시 생략(무한 재생성 방지), Regenerate 경로는 활성만 검사해 새 pending 허용 |

## 스모크 검증(테스트 환경·가짜 응답 — 외부 호출 0건)

- 3-S 통합 스모크: 봇 꺼짐 → 생성 잡 즉시 종료 / 켜짐 → 안전 종료 / 복구
- Phase 6 뒤: T-G 스코프 47 runs · 176 assertions · 0 failures

## Rule ID 커버리지

| Rule ID | 범위 | 테스트 |
|:---|:---|:---|
| GEN-001~003 | 봇 꺼짐·유효 시간·운영자 댓글·이미 답한·차단 2종·숨김·삭제·방문자 대댓글 — 건너뜀 기록 10종 사유 | T-G |
| GEN-004 | 보류+사유(사유 없는 hold는 응답 이상) | T-G |
| GEN-005 | 지시 방어(시스템 프롬프트 불변 단언) | T-G |
| GEN-006~009 | URL·길이·20건 중복·빈 문장·사실 단정 가드 → 1회 재생성 → 보류 | T-G |
| GEN-010·012 | AI 1회 재시도(일시·응답 이상), 비재시도(인증·잔액·민감·잘못된 요청) | T-G |
| GEN-011 | 부분 유니크 인덱스(활성 1행)·운영자 작업 중복 거부 | T-C·T-D |
| RPL-001~003 | 승인 모드 미승인 미발송·자동 모드·모드 전환 소급 없음(행 기록) | T-D |
| RPL-004 | 직전 확인(존재·숨김·선답변)+연결 가드(ACC-005) | T-D |
| RPL-005~006 | 간격 10~40초(성공 사이만)·시간당 상한(경계 포함) | T-D |
| RPL-007 | 성공 응답 후 posted·게시 시각·IG 답글 ID | T-D |
| RPL-008~009 | 재시도 전 게시 확인·5분 간격 최대 2회(posting 유지+retry_on) | T-D |
| RPL-010 | 계정 제한 → `BotSetting.stop!` 전용 결선·재시도 없음 | T-D |
| RPL-011~013 | 거절 사유 4종·수정 이력·직접 작성·삭제 | T-D |
| RPL-014·LRN-002·003·007·SEC-004·005 | 봇 답글 author_kind=bot 저장(학습 제외 근거)·가이드 선행·참조 12쌍·멘션 치환·키 미노출 | T-D·T-G |
| ACC-005·COL-002 | 연결 오류 호출 금지·봇 답글 행 find-or-create | T-D |

## 커버하지 못한 것

- 실제 Instagram `create_reply`의 JSON 본문 수용 여부(10.1.1) — 운영자 1건 실발송 때 확인(14장 #6·#3도 동시)
- 운영 주기 작업 체인(Solid Queue) — 운영 배포 뒤 확인
- 승인·개입 UI(4단계 F8)·봇 켜기 검증 서비스(4단계 F9) — 이번 배치는 서비스 진입점까지
- 생성 프롬프트의 보류 판정 실제 품질 — 4단계 승인 모드 운영에서 확인(가짜 응답으로는 구조만 검증)
