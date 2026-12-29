# 리뷰 기록 — 게시글 생성(F10)(2026-12-29)

## 1차 — CHANGES_REQUESTED (BLOCKER 1 · CRITICAL 1 · MAJOR 1 · WARNING 4)

| 등급 | 내용 | 해소 |
|:---|:---|:---|
| BLOCKER B1 | 발행 체인에 caption 미전달 — 본문 없는 캐러셀이 운영자 명의로 공개될 뻔함(전수 grep 확인) | client caption 파라미터+서비스 전달+query 단언 이중 방어 |
| CRITICAL C1 | 발행 TOCTOU(더블클릭·재클릭 → 잡 2개 동시 통과 → 2회 공개 발행) | 서비스 claim CAS(update_all)+컨트롤러 approve CAS+경합 테스트 |
| MAJOR M1 | 잡 중간 사망 시 publishing 영구 고정 — [다시 발행] 불가·사유 없음 | fail_stale_publishing!(10분)·index·edit 호출·테스트 |
| W1 | failed 행 "다시 발행" 도달 불가 | 제거(+publishing 잔존 "상세 보기") |
| W2 | media_publish 빈 id 성공 처리 | 빈 id → temporary(published_at nil 단언)+컨테이너 빈 id 즉시 실패 |
| W3 | add_image 상태 가드 없음 | non-draft 422+테스트 |
| W4 | 주석-동작 불일치 | 주석 정정 |

통과: PUB-001~006 전 규칙·SEC-001(공개 경로 전수 확인 — uploads·setups·sessions뿐)·SEC-004(로그 사유·클래스명만)·경로 순회 방어(32hex+정수)·PUB-002 빈 id 보강까지.

## 2차 — APPROVED

- 7건 전부 diff 검증·전체 게이트 재실행 일치(843 runs 3,556 assertions·RuboCop 0·Brakeman 0·zeitwerk OK)
- update_all 이후 dirty 원복 함정(@draft.reload 해소) 전수 확인·fail_stale_publishing!은 post_drafts 전용(타 도메인 무관)
- 잔존 관찰 3건(이관): edit 로딩 순서상 stale 마감 후 1회 새로고침 필요(UX 미세)·컨트롤러 approve CAS 단독 경합 테스트 여유 시 보강·CAS 패배 시 warn 로그 미세 오염

## 브라우저 실행 검증(오케스트레이터 — 3100 테스트 서버)

- 전체 체인: 초안 생성→사진 2장 순차 업로드→공개 URL(비로그인 200·오류 토큰 404)→[초안 생성](Z.ai 스텁 잡)→캡션 반영→[승인·업로드](인스타 스텁 잡)→발행 완료 배지·published 삭제 버튼 미노출
- **실행 검증에서 발견·해소: edit 뷰 폼 중첩 CRITICAL**(button_to가 수정 폼 내부 중첩 → 브라우저가 안쪽 폼 폐기 → 두 버튼 완전 무동작 — 단위 테스트 미탐지 유형) + publishing 잔존 "다시 발행" 라벨 정정
