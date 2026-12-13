# FIX3 — sw.js 시작 화면 복원 가드 교체 (sec-fetch-site → referrer)

## 변경 파일
- `public/sw.js` (유일)

## 원인
Turbo Drive visit fetch가 SW navigate 분기로 들어오는데, 임베디드 브라우저 환경에서 `Sec-Fetch-*` 헤더가 없어(null) 기존 가드가 "none"으로 간주되지도 통과로 판정되지도 못 해 last_path 302 복원이 사이드바 링크("/") 클릭에도 동작했다.

## 수정 내용
- `restoreLastPath`의 sec-fetch-site 헤더 가드를 **referrer 기반 가드**로 교체:
  - `request.referrer`의 origin이 SW 오리진과 같으면(화면 안 링크·Turbo visit·새로고침) `networkFirstNavigation`으로 통과.
  - referrer 없음(주소창 직접 접근·PWA 시작)일 때만 last_path 복원 302.
  - 헤더 비의존이라 Sec-Fetch-* 미전송 환경에서도 동작.
- 상단 주석과 fetch 핸들러 ④ 주석을 referrer 기준 문구로 정리. 다른 로직 무변경.

## 검증
- `node --check public/sw.js` → 통과(OK).
- RuboCop 대상 아님(JS), 테스트 불필요(브리핑 기준).

## Rule ID
- PRD 13.4(PWA 시작 화면 복원), SEC-004 준수(비밀값 없음).
