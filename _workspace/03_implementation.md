
## 예약 초안 편집 불가 결함(2027-01-01 — 운영 실측 "예약된 게시물이 수정이 안 됩니다")

- **원인 3겹**: ① index 상태 case에 scheduled 분기 없음(편집 버튼 없이 삭제만) ② update 캡션 허용이 draft 한정(scheduled 저장 무시) ③ **첫 가드가 status != "draft"면 raise** — scheduled도 조용히 튕겨냄(2번 수정만으론 실패하는 3중 차단) ④ edit 캡션 편집 카드도 draft 전용 렌더
- 해소: index scheduled 행 [이어서 편집] 노출·캡션 허용 draft+scheduled 확장(generating 거절 유지)·첫 가드 generating 한정 정정·편집 카드 draft+scheduled 렌더(행 작업 버튼은 draft 전용 유지 — 컨트롤러 한정과 정합)
- PUB-001 정합: scheduled는 발행 예정 상태라 캡션 수정 안전(발행은 시각 도래 시 현재 캡션으로 수행)
