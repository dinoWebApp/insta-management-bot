
## 리뷰 루프·최종(예약 발행)

- 1차: CHANGES_REQUESTED(CRITICAL 1·WARNING 2) → 수정 → 재검토 **APPROVED**(순수 Ruby 재검증 포함)
- 최종 게이트: **884 runs, 3,717 assertions, 0 failures** · RuboCop 0(199 files) · Brakeman 0

## 신규 커버

- 모델: schedule!/cancel_schedule! 전이·과거/현재 거절·publish_due? 경계(travel)·scheduled→publishing 허용·fail! scheduled 전이(temporary 복귀/permission 고정)
- 스캔 잡: due 큐잉·미래 스킵·무행 종료·**2틱 무한 루프 회귀 테스트**
- 발행: scheduled+due claim→published(scheduled_at 정리)·scheduled+미래 거절·approved 즉시 발행 회귀
- 컨트롤러: 승인·예약(합성·과거 거절·누락 거절)·취소·변경·SEC-001·"25:99" 500 방어
- 브라우저: draft 상태 예약 카드 렌더(조건 결함 수정 후)·예약 설정→취소 복귀 실측
