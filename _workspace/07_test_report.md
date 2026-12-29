# 테스트 기록 — 게시글 생성(F10)(2026-12-29)

## 스코프(파형별)

- 기반: 75 runs 180 assertions(4회 반복 안정) → 보강 후 25 runs(모델)
- A웨이브: 11 runs 42 assertions / B웨이브: 15 runs 56 assertions / C웨이브: 21 runs 120 assertions
- 리뷰 수정 후 스코프: 82 runs 318 assertions 0 failures
- C 수정 후 컨트롤러: 23 runs 130 assertions(회귀 없음)

## 게이트(최종)

| 항목 | 결과 |
|:---|:---|
| 전체 테스트 | **843 runs, 3,556 assertions, 0 failures, 0 errors, 0 skips** |
| `bin/rubocop` | 195 files, no offenses |
| `bin/brakeman` | No warnings |
| `bin/bundler-audit` / `bin/importmap audit` | No vulnerabilities / No vulnerable packages |
| `zeitwerk:check` | OK |

## 커버리지 요약(신규)

- 모델: 상태 전이 전수·잘못된 전이 방어·fail! temporary 복귀/permission 고정·mark_draft!·fail_stale_publishing!(10분 경계)·image_url 빌드·토큰 자동 생성
- ImageStore: JPEG 매직바이트·MIME·8MB·10장 상한·토큰 경로
- UploadsController: 비로그인 200(공개)·오류 토큰 404·Content-Type
- Client: 발행 4메서드·오류 분류(코드 10→권한·4/32→한도·일시)
- 생성: 캡션 예시 프롬프트 포함·blank/길이 초과 1회 재시도·Z.ai 오류 실패·history push
- 발행: 캐러셀/단일 체인·캡션 query 단언·PUB-001 상태 가드·PUB-005 사진·PUB-006 50건·PUB-003 연결·permission/rate_limit failed 고정·temporary 복귀·빈 id transient·stale 마감
- 컨트롤러: SEC-001 전 액션·CRUD·add_image 검증/상태 가드·큐잉 단언·published 삭제 거절

## 운영 확인 항목(배포 뒤)

- 첫 실제 발행 — 권한(`instagram_business_content_publish`) 미부여 시 화면 안내 확인(Meta 앱 권한 추가 절차 안내)
- 실제 사진(아이폰 HEIC→JPEG 변환분) 업로드·캐러셀 발행·인스타 게시물 확인
- 발행 실패 시 사유·재시도 안내 표시
