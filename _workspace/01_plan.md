# 플랜 — CI 실패 수정 + 승인 대기 카드 정합 + 생성 톤·토큰 강화 + 운영 실측 4건

- 날짜: 2026-12-13~16 · 모드: 절약(lite) · 규모: **Standard** · 배치 이름: CI 안정성+지표 정합+톤·토큰 강화(5건 묶음)
- 운영·CI 실측(a83a611 푸시 후 GitHub CI 실패 2건·대시보드 승인 대기 카드 3 vs 함 2·길고 아부성 답글·MAX_TOKENS 3000도 초과 실패) + 12-16 운영 실측(방문자 문장 복사 역할 뒤집힘·"드세요용/안되용/죵" ㅇ 오타·문어체 "백미랍니다")

## 원인(진단 완료)

| 문제 | 원인 |
|---|---|
| CI: RegenerateReplyJobTest — ZAi::ConfigurationError | 잡이 실제 `ZAi::Client.new` 생성 — CI(키 없음)에서 초기화 실패. WebMock은 HTTP만 가로챔. 기존 테스트는 `Client.new(api_key: "test-key")` 주입 방식이라 문제 없었음 |
| CI: DashboardsControllerTest 간헐 RecordInvalid | `create_comment!`의 `instagram_comment_id: "comment-#{next_number}"` 시퀀스가 케이스마다 1부터 리셋되며 잔존 행과 유니크 검증 충돌 |
| 승인 대기 카드 3 vs 함 2 | 함은 `bot_pending_replies`(운영자 대댓글 제외)인데 카드 `pending_now`는 전체 pending |
| 답글이 길고 아부성·"생성 실패: ResponseError" 반복 | reasoning high 상향 부작용 — 프롬프트에 담백·간결 지시 없음·MAX_TOKENS 3000도 사고 토큰 초과 |
| 방문자 문장 복사·역할 뒤집힘·방문자 오타 재현("기대하서도") | 지시는 있으나 미흡 — 운영자=만드는 사람/방문자=먹는 사람 역할 명확화·방문자 오타 금지 필요 |

## 수정(구현 완료 — af18c576·8fe56b06 두 Developer 위임)

1. test_helper — 전역 더미 z_ai.api_key(`||=`·@options 재구성 — 실제 키 보존)
2. collection_test_data — 식별자에 SecureRandom.hex(4) 접미사(유니크 충돌 제거)
3. TodayMetricsQuery#pending_now — 운영자 대댓글 있는 댓글 제외(bot_pending_replies SQL 동치 — 카드↔함 정합)
4. GenerateReplyService — 시스템 프롬프트에 "짧고 담백하게(1~2문장·과장된 칭찬·아부 금지·사실 위주)"·"방문자 댓글의 문장을 복사하지 않는다(예시 포함)"·"역할 명확화(운영자=만드는 사람/방문자=먹는 사람 — 방문자 입장의 말을 옮겨 쓰지 않는다)"·"방문자 댓글의 오타·맞춤법 오류도 따라 쓰지 않는다"·TYPO_CORRECTIONS에 기대하서도→기대하셔도·하서→하셔·pasta→파스타(대소문자 무시)
5. MAX_TOKENS 3000→5000(high 사고 토큰 3000도 초과 실측 — 상한일 뿐 실제 소모분만 과금)

## 대상 파일·테스트

- generate_reply_service.rb·today_metrics_query.rb·test_helper.rb·collection_test_data.rb·관련 테스트 4파일·PRD 9.2·10.2·19장 요약

## 완료 조건

- 로컬 게이트(688 runs 0 failures)+**GitHub CI 재실행 녹색**(CI 실패 2건 수정의 검증 — 오케스트레이터가 gh run으로 확인)

## 파이프라인

- Standard: Phase 3 Developer(2회 위임) → Phase 5 Reviewer(1차 CHANGES_REQUESTED BLOCKER 1 — pasta 교정 멘션 오염 → 체인 재배치 → 재리뷰 APPROVED) → 게이트 → Phase 9
- Phase 8 브라우저 실측 생략(쿼리·서비스 로직 — 화면·JS 무변경)
