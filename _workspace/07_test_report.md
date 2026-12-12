# 07_test_report.md — Batch E (2026-12-12)

## 테스트 게이트 최종

| 항목 | 결과 |
|---|---|
| `RAILS_ENV=test tmp/rt.sh bin/rails test` | **623 runs, 2726 assertions, 0 failures, 0 errors, 0 skips** |
| `bin/rubocop` | 160 files inspected, no offenses |
| `bin/brakeman` | No warnings found |
| `bin/rails zeitwerk:check` · `bin/rails tailwindcss:build` | 통과(3-S 기록 참조) |

- 배치 게이트(620 runs·2712 assertions) 이후 **Phase 8 실행 검증에서 발견한 결함 2건 수정**으로 +3 runs·+14 assertions.

## Phase 8에서 발견·수정한 결함과 테스트

### 1. `ko.datetime.distance_in_words` 번역 누락(1단계 때부터 존재)
- 증상: 대시보드 '봇 상태' 카드 '다음 수집까지'가 `Translation missing: ko.datetime.distance_in_words.x_minutes`로 표시(COL-005). `distance_of_time_in_words` 호출은 Batch D 이전부터 있었으나 `config/locales/ko.yml`에 `datetime.distance_in_words` 블록이 없었다. 브라우저 실측에서 처음 노출(grep 기반 검증은 잡지 못함).
- 수정: ko.yml에 표준 한국어 블록 추가(half_a_minute~almost_x_years, one/other).
- 테스트: `dashboards_controller_test.rb` — `CollectionState(last_attempt_at: NOW)`로 '다음 수집까지' 렌더 → `Translation missing` 부정 + 기대 표기(`distance_of_time_in_words(NOW, NOW + 수집 주기, include_seconds: true)`)와 일치 단언. DateHelper 포함.

### 2. 대시보드 '오늘 달린 댓글' 500(Batch D부터 존재 — CRITICAL)
- 증상: 대댓글(계정주인 대댓글, 같은 표 parent_id)이 달린 댓글이 '오늘 달린 댓글' 목록에 오면 `_today_comments.html.erb`의 `active_reply` 람다가 `comment.replies`(= 댓글 트리 대댓글, InstagramComment — status 열 없음)에서 `r.status`를 불러 `ActionView::Template::Error` 500. 실제 운영 데이터(운영자가 답을 단 댓글)에서는 반드시 대댓글이 있으므로 실사용 500급 결함.
- 원문: `comment.replies.to_a.find { |r| %w[pending posting posted].include?(r.status) }` — `InstagramComment#replies`는 class_name "InstagramComment"(댓글 트리)이고 봇 답글은 `InstagramReply`(GEN-011 활성 1행+이력)다.
- 수정:
  - `DashboardsController` — `bot_replies_by_comment(comments)` 신설: `InstagramReply.where(instagram_comment_id: ...).order(created_at, id).group_by(&:instagram_comment_id)`(뷰에서 쿼리하지 않게 @변수로 전달). `today_comments`의 `includes(:replies)` 제거(템플릿이 더는 쓰지 않음).
  - `_today_comments.html.erb` — 람다가 전달받은 `bot_replies_by_comment`를 쓰도록 교체(활성 pending/posting/posted 우선, 없으면 최신 이력 — 의미는 기존과 동일).
  - `show.html.erb` — 파셜에 `bot_replies_by_comment` local 전달.
- 테스트 2건 신설: ① 대댓글(`create_owner_reply!`)+보류 답글 → 200 + '보류' 배지(500 회귀 방지) ② 거절 이력+pending 활성 병존 → 댓글 배지는 '생성·승인 대기', '거절됨' 배지는 오늘 생성된 답글 카드의 이력 1곳만(GEN-011).

## 배치 테스트 구성(E1~E4·3-S 요약 — 파형 기록 `_workspace/parallel/E*/03_implementation.md`)

- E4(`_workspace/parallel/E4/03_implementation.md` 별도 존재): R-2 posting 임대 CAS 회귀 3건 + RPL-008 정합 갱신 2건 + M6 revise_text! 시각 고정 + CSRF 켠 통합 테스트 신설(`csrf_protection_test.rb`).
- 3-S 통합: 기존 스위트 전부 통과 — 코드 수정 0건(계약 전부 일치).
- 테스트 환경 주의(재확인): `bin/rails test` 실행이 fixtures 로딩으로 테스트 DB의 시드 행(operators 등)을 지운다 — 실행 검증용 시드(`tmp/seed_phase8.rb`)는 테스트 실행 **뒤에** 다시 돌려야 한다(이번 Phase 8에서 재확인).

## 미수정·이관

- 없음 — 본 배치에서 발견된 결함은 2건 모두 수정·검증 완료.
