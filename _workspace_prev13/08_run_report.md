# Phase 8 — 실행 검증 기록 (브라우저 실측, RAILS_ENV=test 3100 — 대시보드 방어적 재설계)

## 실측 결과(전부 통과)

| 항목 | 실측 |
|---|---|
| 프레임 src 제거 | 대시보드 프레임에 src 속성 없음·서버 렌더 콘텐츠(h3 4종) 표시 — `/dashboard_live` 응답 프레임도 src 없음(Turbo 자동 재로드 루프 원천 차단) |
| fetch 교체 정상 | 컨트롤러 refresh() 호출 → 내용 교체·**문서 유지**(marker 생존 — 전체 리로드 없음) |
| 실패 시 유지 | fetch reject 상태로 refresh() → 예외 없음·내용 완전 유지 — 사라짐 구조적으로 불가 확인 |
| 초안 보호 가드 | 프레임 내 details[open] 삽입 → refresh 스킵(표식 유지 — 교체 없음) |
| SEC-001 | /dashboard_live 비로그인 302 |

## 검증 중 발견·해소

- 브라우저에서 프레임 src가 계속 렌더됨 → **test 서버 프로세스의 옛 ERB 템플릿 캐시**(소스 수정 후 서버 재시작으로 해소 — 재시작 후 src 없음 확인). 운영은 kamal 재배포로 새 프로세스라 무관.

## 게이트(최종)

- 660 runs 2,952 assertions 0 failures(직렬) · RuboCop 165 files 0 offenses · Brakeman Security Warnings 0
- FIX2(가드)는 컨트롤러 JS만 변경 — Ruby 게이트 변동 없음·dashboards_controller_test 20 runs 112 assertions 0 failures 재확인
- 검증 서버 3100 종료·시드 복원 완료

## 운영 확인 운영자 몫

- iOS Safari에서 대시보드가 유지되는지(본 장애 — src 자동 로드를 없애 실패해도 사라질 경로 제거)
- 대시보드를 오래 열어두고 수정 입력 중에도 초안이 유지되는지
