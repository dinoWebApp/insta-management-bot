
## 리뷰 루프·최종

- 1차: CHANGES_REQUESTED(CRITICAL 1·WARNING 2) → 수정 → 재검토 **APPROVED**(순수 Ruby 10케이스 재검증)
- 최종 게이트: **856 runs, 3,605 assertions, 0 failures** · RuboCop 0(196 files) · Brakeman 0

## 신규 커버

- 캡션 교정: 나박김치+메뉴/맛집 공존→🥬(CRITICAL 회귀)·간식+🥬 유지·순수 공용 🍴·새우→🍤·멱등
- 답글: 김치→🥬·새우→🍤 매핑·해물 그룹 새우 제외·체인 적용 회귀
- SEC-005: 캡션 예시 @멘션 마스킹(요청 본문 단언)
