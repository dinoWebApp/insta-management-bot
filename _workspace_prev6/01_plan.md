# 01_plan.md — Batch E(잔여 과제 + 전 화면 UI 리퍼블리싱) 병렬 배치 플랜 (2026-12-12)

- 규모: Full · 병렬 배치 · 절약 모드. 사용자 요청: ① 잔여 과제 처리 ② 전 화면 UI를 UI Bowl 트렌디 참조로 리퍼블리싱
- 파형: `2(문서: PRD 13장 디자인 가이드 갱신) → 3-P(E1 디자인 기반·직렬 → E2∥E3∥E4 병렬) → 3-S(통합·ko.yml) → 4 → 5 → 6? → 8(실행 검증 + 화면 캡처) → 9`

## 태스크

| 태스크 | 소유 파일 | 내용 |
|:---|:---|:---|
| E1 디자인 기반(직렬) | `app/views/layouts/*`, `app/helpers/application_helper.rb`(신규 헬퍼), `app/assets/stylesheets`(필요 시), 공통 파셜 신규 | 디자인 토큰·사이드바 내비 레이아웃(9.0 IA 4항목 유지)·공통 UI 파셜(카드·배지·테이블 래퍼·버튼·칩·토글·상태점) — UI Bowl SaaS 참조(클래리티·XSTAGE·클로브 AI 등) 기반, PRD 13장 색채 규율 유지 |
| E2 대시보드+설정 | `app/views/dashboards/*`, `app/views/bot_settings/*`, 자기 뷰 테스트 갱신 | E1 토큰으로 리퍼블리싱(지표 카드·경고·승인 대기 함·설정 섹션 폼+토글) |
| E3 댓글함+로그인·연결 | `app/views/comment_inboxes/*`, `app/views/sessions/*`, `app/views/instagram_connections/*`, `app/views/setups/*`, 자기 뷰 테스트 갱신 | E1 토큰으로 리퍼블리싱(필터 칩·테이블·행 작업·배지·검색 바 + 로그인·연결·최초 설정 화면) |
| E4 잔여 과제 | `app/jobs/send_replies_job.rb`·`app/services/reply_deliveries/deliver_reply_service.rb`(R-2 임대), `test/models/instagram_reply_test.rb`(M6), `test/jobs/send_replies_job_test.rb`(R-8), `test/integration/*`(CSRF 신규) | R-2 posting 임대 CAS(동시 재처리 이중 POST 창 제거 — R-7 동시 흡수) · M6 revise_text! 테스트 경합 수정(at: 고정) · R-8 R-1 테스트 변별력 강화(구·신 구분 단언) · CSRF 켠 통합 테스트 신설 |
| 3-S 통합 | ko.yml 판단, 최종 조정, 전체 게이트 | — |

## 잔여 과제 처리 범위

- 진행: R-2(posting 임대 CAS — 동시 재처리 이중 POST 창 제거, R-7 흡수) · M6(revise_text! 테스트 1ms 경합 — at: 고정) · R-8(R-1 테스트 변별력) · CSRF 켠 통합 테스트
- 진행 불가(보고): #3(개인 계정 필요)·#7(시간 관찰) — 운영 전환 후
- 리뷰 MINOR/SUGGEST 기록 이관: W3 성능·SUGGEST 3건(제품 판단) — 이번 배치 밖

## UI Bowl 참조 (`_workspace/ui/ui_reference_e.md`로 정리)

- 레이아웃: [피처링](https://uibowl.io/website/피처링?patterns=AI&patternName=인플루언서%20리스트업)·[아치캘린더](https://uibowl.io/website/아치캘린더?patterns=메인) — 좌측 사이드바 내비+상단 헤더+콘텐츠 영역(SaaS 어드민 표준)
- 테이블·목록: [클로브 AI](https://uibowl.io/website/클로브%20AI?patterns=내역&patternName=자금현황)·[XSTAGE](https://uibowl.io/website/XSTAGE?patterns=내역) — 사이드바+상단 지표+테이블 내역 / [리블](https://uibowl.io/website/리블?patterns=통계·리포트) — 지표+게이지+테이블 대시보드
- 카드: [마이크로소프트 클래리티](https://uibowl.io/website/마이크로소프트%20클래리티%20(Microsoft%20Clarity)?patterns=설정) — 설정 카드 그리드+배지
- 토글: [레뷰](https://uibowl.io/website/레뷰%20(REVU)?patterns=마이페이지&patternName=간편로그인)·[알파스퀘어](https://uibowl.io/website/알파스퀘어?patterns=알림) — 항목별 토글 리스트
- 검색 바: [빗썸](https://uibowl.io/website/빗썸?patterns=검색&patternName=입출금%20자산) — 좌측 필터+검색 사이드바

## Rule ID

DSH-001~004 · RPL-001~003·009~013(R-2 임대·작업 버튼) · SEC-001(CSRF·로그인) · 12.5(색+텍스트) · 13장(색채 규율·검수 체크리스트)

## 리스크

- 리퍼블리싱이 기존 뷰 단언(문구·클래스)을 깨뜨릴 수 있음 → 각 화면 태스크가 자기 뷰 테스트를 갱신(소유권 명시)
- 사이드바 전환은 9.0 IA(4항목 고정·데스크톱 우선·모바일 확인·승인 가능)를 유지하는 범위에서
- R-2 임대 CAS는 RPL-009 재시도와 정합(T-D 정합 검토 — 리뷰어 권장) → 수정 뒤 기존 send_replies_job 테스트 유지 확인
