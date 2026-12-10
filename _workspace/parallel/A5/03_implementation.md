# A5 — 봇 설정 모델(F9 데이터 계약)

## 파일
- 신규: `app/models/bot_setting.rb` (1개)

## 공개 메서드
- `self.current` — 1행 조회, 없으면 기본값 생성. 경합은 singleton_key 유니크 제약 + `RecordNotUnique` rescue로 방어
- `stop!` — `enabled = false`로 봇 정지(ACC-005·RPL-010). 봇 켜기 공개 메서드는 없음(RPL-014 검증은 4단계 서비스 몫)
- `blocked_username_list` / `blocked_username_list=` — '@' 제거 + 소문자 + strip + uniq 후 JSON 배열 저장
- `blocked_keyword_list` / `blocked_keyword_list=` — strip + uniq 후 JSON 배열 저장
- `bot_on?` — `enabled?` 위임

## 검증 규칙
| 항목 | 규칙 |
|---|---|
| singleton_key | presence + uniqueness |
| enabled | inclusion [true, false] |
| mode | inclusion %w[auto approval] |
| collection_interval_minutes | 정수 1..15 |
| target_post_days | 정수 7..90 |
| reply_validity_hours | 정수 1..72 |
| hourly_send_limit | 정수 1..100 |
| reply_max_length | 정수 50..1000 |
| tone_guide | 최대 2000자 |
| ai_model | inclusion AI_MODELS(glm-5.3-flash/5.3/5.4, PRD 10.2) |
| blocked_usernames/keywords | presence + 문자열 배열 커스텀 검증(begin/rescue 블록) |

## 적용 Rule ID
F9 수용조건(범위 밖 값 저장 금지) · LRN-005 · RPL-014(데이터 기초만, 켜기 로직은 미포함) · ACC-005 · RPL-010(`stop!`)

## 검증 결과
- `ruby -c` Syntax OK · `bin/rubocop` 1 file inspected, no offenses
- 스모크(트랜잭션 롤백): 기대 출력과 전부 일치
  - defaults=true mode=auto ai=glm-5.3-flash interval=1
  - out_of_range_invalid=true / bad_model_invalid=true
  - saved=true users=["foo","bar"] keywords=["광고"]
  - stopped=true singleton=1
- 단위 테스트: 미작성(Parallel 배치 — Tester 전담)
