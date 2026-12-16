# Phase 3 — 구현 기록 (Developer-lite 2회 위임·유실 복구 재작성)

> 원본 기록이 _workspace mv 실패로 유실되어 af18c576·8fe56b06 보고 내용으로 재작성했다.

## 1차 위임(af18c576) — CI 안정성+카드 정합(4파일)

1. test/test_helper.rb — 전역 더미 z_ai.api_key(`||=`·@options 재구성) — CI 키 없는 환경에서 ZAi::Client.new 초기화 ConfigurationError 해소. WebMock이 HTTP 가로챔. client_test는 임시 변경·복원 구조라 무충돌
2. test/support/collection_test_data.rb — create_post!·create_comment! 식별자에 SecureRandom.hex(4) 접미사 + require "securerandom" — 시퀀스 리셋 간헐 RecordInvalid 해소
3. app/queries/dashboards/today_metrics_query.rb — pending_now가 운영자 대댓글 있는 댓글의 답글 제외(bot_pending_replies 동일 조건 — 카드↔함 정합, 9.2·RPL-001)
4. test/queries/dashboards/today_metrics_query_test.rb — 운영자 제외 테스트 1건(제외 1+카운트 1)

## 2차 위임(8fe56b06) — 톤·토큰 강화(2파일)

- generate_reply_service.rb — 시스템 프롬프트 "짧고 담백하게(1~2문장·과장된 칭찬·아부 금지·사실 위주)" 지시 추가 + MAX_TOKENS 3000→5000(high 사고 토큰 3000도 초과 실측 — 상한일 뿐 실제 소모분만 과금)
- generate_reply_service_test.rb — max_tokens 단언 5000 갱신 + 담백 지시 단언 추가
- 구현 중 발견: pasta 교정 테스트 2건 실패는 오타 교정 뒤 음식 이모지 체인 적용(🍝)이 정상 동작이라 예상값에 이모지 반영(체인 무변경)

## 6차 위임(역할 혼동 BLOCKER 수정) — 체인 재배치

- generate_for_comment 체인을 apply_typo_corrections → restore_mentions → apply_food_emoji_rule 순으로 재배치 — pasta ASCII 교정이 복원된 실제 멘션(@pasta_lover)을 오염하는 BLOCKER 해소
- PRD 10.2 ⑤ 3차·4차 체인 서술 교체 + 멘션 오염 회귀 테스트 1건(username pasta_lover)
- 검증: RuboCop 0·65 runs 237 assertions 0 failures

## 검증 요약(최종)

- RuboCop: 167 files, no offenses
- 스코프: generate_reply_service_test 68 runs 253 assertions 0 failures
- 전체: 688 runs 3,008 assertions 0 failures(직렬)
- GitHub CI: a83a611 시점 실패 2건 → 5건 묶음 푸시 후 **success 확인(49113571643)**

## 미해결·이관

- regenerate_reply_service_test 단독 로드 NameError(기존 구조 — 형제 테스트 상수 참조, 후속 정리 권장 — 리뷰 비고)
- 건너뜁 사유 무행 종료 시 화면 안내 문구(Phase 8 판단 권장 — 리뷰 WARNING)
- Solid Queue 실패 잡 모니터링(DSH-003) 백로그
- 연결 확인 실패 2회(03:13·11:33) — Instagram 클라이언트 실패 로깅 추가로 원인 파악 예정(별도 배치)

---

# Phase 3 — 운영 실측 4건 수정 (2026-12-16 위임)

## 변경 파일 (4개)

1. `app/services/reply_generations/generate_reply_service.rb`
   - `call` 댓글 루프에 begin/rescue — `ActiveRecord::RecordNotUnique`를 잡아 그 댓글만 건너뜁(`skipped += 1`·`next`), 잡 전체 중단 방지(GEN-011 경합 — 2026-12-16 운영 실측: GenerateRepliesJob이 UNIQUE constraint failed로 전체 중단)
   - TYPO_CORRECTIONS 2쌍 추가: `"드세요용" => "드세요"`, `"안되용" => "안돼요"`(긴 키워드 우선 순서 유지 — 기존 "하서" 아래, 기존 8쌍 무변경)
   - 시스템 프롬프트 문장 2개 추가("방문자 댓글의 문장을 그대로 복사…" 문장 뒤): ① 방문자 댓글 인용·어미 재사용 금지("먹고싶어지네용"·"~죵" 예시) ② 운영자 1명 — "저희" 복수 표현·문어체("그 맛이 진짜 백미랍니다") 금지
2. `app/services/instagram/client.rb`
   - 신규 `log_failure`(warn 레벨): 오류 응답(4xx·5xx) 시 `[Instagram::Client] GET /v27.0/... -> http_status=400 error=InvalidTokenError code=190` 형식 기록, 타임아웃·연결 오류 시 예외 클래스명 기록, non-json-body도 기존 info 로그에서 warn 실패 로그로 전환. 토큰·body·accessToken·방문자 아이디 비노출(SEC-004)
3. `test/services/reply_generations/generate_reply_service_test.rb`
   - RecordNotUnique 경합 테스트 — `InstagramReply.exists?`를 임시 스텁(false)해 첫 호출 시점에 경합자가 행을 만들게 하고 create!의 유니크 제약 충돌을 재현. 첫 댓글 건너뜀(행 1개 유지)·두 번째 댓글 정상 생성·예외 없음 단언
   - "드세요용"→"드세요"·"안되용"→"안돼요" 교정 테스트 2건
   - 프롬프트 문장 단언 3건("인용해 답을 구성하지 않는다"·"복수 표현을 쓰지 않고"·"문어체 표현")
4. `test/services/instagram/client_test.rb`
   - 오류 응답 실패 로그 테스트(http_status=400·code=190·경로 포함·토큰 비노출)·타임아웃 실패 로그 테스트(Net::OpenTimeout 기록·토큰 비노출)

## 검증

- `bin/rubocop` — 167 files, no offenses
- `bin/rails test test/services/reply_generations/generate_reply_service_test.rb test/services/instagram/client_test.rb test/queries/dashboards/` — **128 runs, 390 assertions, 0 failures, 0 errors**
- `bin/brakeman` — No warnings found

## 적용 Rule ID

GEN-011(경합 안전 방어 — 새 행 없이 건너뜀)·GEN-010 무변경·SEC-004(로그 비노출)·10.2(교정 사전 확장·프롬프트 지시) — RPL-001·9.2·기존 보정 체인(오타 교정→멘션 복원→음식 이모지→가드) 무변경

## 구현 비고

- 테스트 경합 흉내: `PendingTargetsQuery`가 활성 답글 있는 댓글을 배치에서 이미 제외하므로 "미리 행 생성" 방식은 rescue 경로를 커버하지 못함 — exists? 첫 호출 시점에 다른 경합자가 행을 만드는 방식으로 exists? 확인~create! 사이 실제 경합 창을 재현했다
- ①의 rescue는 루프 내 개별 처리 전체(begin)를 감싸며 기존 call 구조·카운트 로직 유지

