# 08_run_report.md — 실행 검증 기록 (Batch R, Phase 8)

- 일자: 2026-12-10 · 환경: `RAILS_ENV=test bin/rails server -p 3100`(잡 어댑터 `:test` — 어떤 요청을 보내도 외부 API가 호출되지 않음) · 방법: curl + 테스트 DB 직접 조작

## 기동

- 자산 빌드 `bin/rails tailwindcss:build` 성공
- 기동 전 확인: 테스트 DB 연결 행 0·운영자 0(임시 운영자 1명 생성 후 검증), 실제 토큰 없음
- 기동 신호(`Listening on`·`Use Ctrl-C to stop`) 확인, `/up` 응답 200

## 화면·동작 확인 (로그인 후)

| # | 상태 | 확인 내용 | 결과 |
|:---|:---|:---|:---|
| 1 | 비로그인 | `/instagram_connection` → 로그인 화면 리다이렉트 | OK |
| 2 | 연결 전 | 절차 안내 5단계, 'API setup with Unified login'·`instagram_basic`·`instagram_manage_comments`·'Instagram Tester'·비즈니스 포트폴리오 문구 표시. 옛 권한 이름·'지금 갱신'·'만료까지'·`graph.instagram.com` 노출 0건 | OK |
| 3 | 지금 확인 | `POST /instagram_connection/check` → 303(`/instagram_connection?checking=1`), 안내 문구·자동 새로고침 표시 | OK |
| 4 | 토큰 제출 | 303 리다이렉트, '검사 중' 안내, 단계 라벨 ①②③ 표시, 토큰 원문 HTML 노출 0건 | OK |
| 5 | 정상 연결 | 배지 '정상', 계정 정보에 '마지막 확인'·'확인 이력 없음'·'지금 확인'(액션 `/instagram_connection/check`)·'연결 해제', 토큰은 마지막 4자리만. 만료·갱신 행 없음 | OK |
| 6 | 확인 실패 | 배지 '확인 실패', 안내 "연결 확인에 실패했습니다. 다음 검사 때 다시 시도합니다." + 오류 메시지 | OK |
| 7 | 오류 | 배지 '오류', 안내 "연결에 문제가 있습니다. 봇을 멈췄습니다." + 오류 메시지 + 재연결 안내 | OK |

## 로그 스캔

- 오류 키워드(`FATAL`·`Error`·`Exception`·`NameError`·`Uninitialized constant`·`Zeitwerk`·`RoutingException`·`ECONNREFUSED`·`timed out`) 0건
- 경고(Warn) 0건 — [수정 필요] 0건
- 외부 호스트(`graph.facebook.com`·`graph.instagram.com`) 0건 — 외부 API 실호출 없음(PRD 12.6)

## 마무리

- 서버 종료(포트 3100 비움), 테스트 DB 임시 행 삭제(운영자·연결·검사·봇 설정 모두 0), 쿠키·CI 로그 삭제
- 미실시: 브라우저 스크린샷(구성·클래스 변경 없이 문구·행만 바뀌었고, 컨트롤러 테스트가 화면 문구를 고정함)
