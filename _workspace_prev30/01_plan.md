# 플랜 — 게시글 예약 발행(2027-01-01)

- 모드: 절약(lite) · 규모: **Standard** · 배치 이름: 게시글 예약 발행

## 배경(공식 API 확인 2026-12-29)

인스타 콘텐츠 발행 API는 예약 파라미터가 없다(media_publish 즉시 발행) — 업계 표준 방식인 **우리 앱이 예약 시각을 보관→시각에 발행 체인 실행**으로 구현. 기존 PublishService·PUB-001~006 재사용.

## 설계

1. **마이그레이션**: post_drafts에 `scheduled_at`(datetime·nullable) 추가(추가 전용).
2. **상태**: STATUSES에 `scheduled` 추가 — draft →(승인·예약) approved →(예약 저장) scheduled →(시각 도래) publishing → published. 취소: scheduled→approved(scheduled_at nil).
3. **모델**: `schedule!(at)`(approved→scheduled·at=시각·**at > Time.current 검증** — 과거 거절)·`cancel_schedule!`(scheduled→approved·scheduled_at nil)·STATUSES·badges용 확인 헬퍼(scheduled_at 미래=scheduled 상태와 정합).
4. **주기 잡**: config/recurring.yml에 1분 주기 `publish_scheduled_drafts`(PublishScheduledPostDraftsJob — 기존 recurring.yml 문법 준수) → `PostDrafts::PublishDueService` 또는 잡 내 스캔: `status: "scheduled", scheduled_at: ..Time.current` → 건별 기존 PublishPostDraftJob(또는 PublishService) 실행 — **기존 발행 체인·오류 3분류 그대로**(지연 발행 시 failure_kind temporary 문구).
5. **발행 진입(CAS) 확장**: PublishService claim을 `status IN (approved, scheduled)`+scheduled는 `scheduled_at <= now` 이중 확인으로 — 이중 발행 방어(CAS) 유지. 컨트롤러 승인 CAS도 draft→approved 유지.
6. **컨트롤러 액션**:
   - 승인·지금 발행(기존 publish 액션 — 무변경)
   - **승인·예약 발행**: params `scheduled_date`(date)+`scheduled_time`(time) → 서버에서 합쳐 Time.zone.parse(Seoul) → approve!+schedule! — **iOS datetime-local 대신 date+time 분리 input**(iOS Safari 호환)
   - **예약 취소**(member POST): cancel_schedule! → approved 복귀
   - **예약 변경**: 취소+재예약(같은 파라미터 처리)
   - 과거 시각·파싱 실패: 한글 안내 거절
7. **화면(edit.html.erb)**:
   - status draft: [승인·지금 발행] + 날짜/시각 input + [승인·예약 발행]
   - status scheduled: 배지 "예약 발행 N월 N일 HH:MM" + [예약 취소] + 날짜/시각 input + [예약 변경]
   - 목록 배지: scheduled → "예약 발행 MM-DD HH:MM"(application_helper 라벨/톤 추가)
8. **PUB 규칙(PRD 19.8)**: PUB-007 예약 발행은 지정 시각 이전에 발행하지 않는다 · PUB-008 예약 시각은 현재 이후로만 설정한다(과거 거절).
9. **PRD**: 8.6(상태 scheduled)·9.7(예약 UI)·11.5(scheduled_at 열)·19.8(PUB-007~008)·F10 — 오케스트레이터.

## 테스트

- 모델: schedule!/cancel_schedule! 전이·과거 시각 거절·STATUSES
- 예약 스캔: due 발행·미래 스킵·scheduled_at 과거 지연 발행
- 발행 CAS: scheduled 상태 claim·이중 확인
- 컨트롤러: 승인·예약 파라미터 합성(Seoul)·과거 거절·취소·변경·기존 즉시 발행 회귀
- recurring 등록 확인(파일 검증)

## 검증

- 스코프: 모델·잡/서비스·컨트롤러 테스트+RuboCop → 게이트(전체·Brakeman) → **브라우저 실측**(예약 설정→배지→취소→재예약; 실제 발행은 스텁 잡으로) → 보고(배포는 별도 요청 — 미배포분 재생성 라벨·이모지 정합 포함)
