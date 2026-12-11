# 08_run_report.md — 실행 검증 기록 (Batch V, Phase 8)

- 일자: 2026-12-11 · 환경: `RAILS_ENV=test bin/rails server -p 3100`(잡 어댑터 `:test` — 외부 API가 호출되지 않음) · 방법: curl + 테스트 DB 직접 확인

## 기동

- 자산 빌드 `bin/rails tailwindcss:build` 성공
- 기동 전 확인: 테스트 DB(`storage/test.sqlite3` — 운영자 개발 DB와 별개)의 운영자·연결·검사·봇 설정 4개 표를 비움, 실제 토큰 없음
- 기동 신호(`Listening on`·`Use Ctrl-C to stop`) 확인, `/up` 응답 200
- 운영자의 개발 서버(3000 포트)는 그대로 두고 다른 포트(3100)를 썼다

## 화면·동작 확인

| # | 상태 | 확인 내용 | 결과 |
|:---|:---|:---|:---|
| 1 | 관리자 없음 | `GET /` → 302 `/setup/new` | OK |
| 2 | 관리자 없음 | `GET /login` → 303 `/setup/new` | OK |
| 3 | 관리자 없음 | `GET /instagram_connection` → 302 `/setup/new` | OK |
| 4 | 관리자 없음 | `GET /setup/new` → 200, '최초 설정'·'계정 만들기' 표시 | OK |
| 5 | 관리자 없음 | `POST /session`(로그인 폼 직접 제출) → 303 `/setup/new` | OK |
| 6 | 관리자 없음 | `POST /instagram_connection`(가짜 토큰) → 302 `/setup/new`, 연결·검사 행 만들어지지 않음 | OK |
| 7 | 관리자 없음 | `DELETE /logout` → 303 `/login` | OK |
| 8 | 계정 만들기 | `POST /setup` → 303 `/`, 로그인 상태로 `GET /` 200 | OK |
| 9 | 로그인 상태 | 연결 화면에 '테스터 초대' 탭 안내와 '비즈니스 Facebook 로그인 > 구성'·'Instagram API(통합 로그인)' 문구 표시 | OK |
| 10 | 로그인 상태 | `GET /login` → 303 `/` | OK |
| 11 | 관리자 있음·비로그인 | `GET /` → 302 `/login`(로그인 화면 표시), `GET /setup/new` → 303 `/login` | OK |
| 12 | 관리자 있음·비로그인 | 틀린 비밀번호 `POST /session` → 422 | OK |

## 로그 스캔

- 오류 키워드(`FATAL`·`Error`·`Exception`·`NameError`·`Uninitialized constant`·`Zeitwerk`·`RoutingException`·`ECONNREFUSED`·`timed out`) 0건
- 경고(Warn) 0건 — [수정 필요] 0건
- 외부 호스트(`graph.facebook.com`·`graph.instagram.com`·`api.z.ai`) 0건 — 외부 API 실호출 없음(PRD 12.6)
- 요청 로그는 테스트 환경의 stdout 파일에 남지 않아, 동작은 응답 코드와 화면 문구로 확인했다

## 마무리

- 서버 종료(포트 3100 비움), 운영자 개발 서버(3000) 가동 확인(`/up` 200), 테스트 DB 임시 행 삭제(4개 표 모두 0), 쿠키·로그 파일 삭제
- 미실시: 브라우저 스크린샷(구조 변경 없이 문구·이동만 바뀌었고, 컨트롤러·통합 테스트가 동작을 고정함)
