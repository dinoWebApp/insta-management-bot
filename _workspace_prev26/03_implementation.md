# 구현 기록 — 게시글 생성(F10·병렬 배치 Full)(2026-12-29)

## 구성·진행

- **Phase 1 기반(직렬)**: post_drafts 표(마이그레이션 1)·PostDraft 모델(상태 전이 8종·mark_draft! 보강)·PostDrafts::ImageStore(JPEG 매직바이트 FF D8·8MB·10장)·UploadsController(SEC-001 유일 공개 예외 — 32hex 토큰·정수 n·Brakeman 경로 순회 경보는 검증된 로컬 변수+File.join으로 해소)·Instagram::Client 발행 4종(media_container/carousel_container/media_status/media_publish — 계정 id는 kwarg)·오류 계층(PublishPermissionError·PublishRateLimitError — RateLimitError 정의 뒤 배치 자동 로딩 함정)·라우트·사이드바·config.x.public_base_url. 787 runs
- **Phase 3-P 병렬 3웨이브**: A(GenerateCaptionService+GeneratePostCaptionJob — 캡션 예시 10개+사진 설명·high·2200자 가드·Z.ai 오류 재시도 없음)·B(PublishService+PublishPostDraftJob — PUB-001~006 가드·캐러셀 3단계·FINISHED 폴링 5초×24·오류 3분류)·C(PostDraftsController 9액션+뷰 3개+Stimulus post_draft_upload_controller(한 장씩 순차 fetch·장별 상표)+application_helper 상태 라벨/톤)
- **리뷰 루프**: 1차 CHANGES_REQUESTED(BLOCKER 1·CRITICAL 1·MAJOR 1·WARNING 4) → B웨이브 Developer 통합 수정 → 재검토 **APPROVED**
- **실행 검증(3100)**: 로그인→초안 생성→사진 2장 순차 업로드(Stimulus data 경로)→공개 URL 비로그인 200(잘못된 토큰 404)→썸네일→[초안 생성](중첩 폼 결함 수정 후)→Z.ai 스텁 잡 실행→캡션 편집 화면 반영→[승인·업로드]→인스타 스텁 발행 잡→**발행 완료 배지**(스크린샷)

## 리뷰 지적(1차 CHANGES_REQUESTED → 재검토 APPROVED)

| 등급 | 내용 | 해소 |
|:---|:---|:---|
| BLOCKER B1 | **발행 체인에 caption 미전달 — 본문 없는 캐러셀 공개 직전** | client media_container/carousel_container에 caption 파라미터+서비스 전달+WebMock query 단언(캐러셀·단일 양 경로·자식 미전송 times:0) |
| CRITICAL C1 | 발행 TOCTOU — 더블클릭 시 잡 2개가 둘 다 통과→2회 공개 발행 | 서비스 진입 update_all CAS(publishing 0행이면 거절)+컨트롤러 approve CAS+경합 테스트(update_all 0행 스텁·assert_not_requested) |
| MAJOR M1 | 잡 중간 사망 시 publishing 영구 고정(복구 불가) | `fail_stale_publishing!`(10분 — temporary→approved 복귀)+index·edit 조회 시 호출 |
| W1 | index failed 행 "다시 발행" 도달 불가 → 제거+approved+temporary 라벨 | 반영(publishing 잔존은 "상세 보기" — 브라우저 실측 보강) |
| W2 | media_publish 빈 id 성공 처리 위험 | 빈 id → TransientPublishError(published_at nil까지 단언)·컨테이너 빈 id 즉시 실패 |
| W3 | add_image 상태 가드 없음(publishing 중 사진 변경 위험) | non-draft 422 JSON+테스트 |
| W4 | 주석-동작 불일치(GEN-010 표기) | 주석 정정(동작 무변경) |

## 실행 검증에서 발견·해소한 결함(단위 테스트가 못 잡는 유형)

1. **edit.html.erb 폼 중첩 CRITICAL** — form_with(수정 폼) 안에 [초안 생성]·[승인·업로드] button_to 중첩 → 브라우저가 안쪽 form 태그 폐기 → **두 버튼이 바깥 수정 폼(PATCH) 제출로 빨려들어 완전 무동작**(3100 실측). 해소: button_to를 form 밖 별도 행으로 이동(카드 시각 유지). 컨트롤러 테스트는 폼 중첩을 못 보는 유형.
2. index publishing+temporary 잔존 행의 "다시 발행" 라벨 표시 문제(10분 stale 마감 전) — "상세 보기"로 정정.

## 검증 스크립트 함정(브라우저 검증 중 기록)

- runner의 WebMock: `WebMock.enable!`+`extend WebMock::API` 필요(최상위 stub_request 없음)·**스텁 응답 content는 반드시 이중 인코딩 문자열**(`{caption: "..."}.to_json`) — 객체로 넣으면 chat_json이 Hash를 주고 parse_caption의 JSON.parse(Hash#to_s)가 실패해 "응답이 비어 있음" 오진
- ZAi 클라이언트는 finish_reason != "stop"이면 ResponseError — 스텁에 finish_reason: "stop"+usage 필수
- 테스트 실행(빈 fixtures)이 post_drafts·operators 표를 비움 — **브라우저 검증 전 시드 재실행+테스트 실행 금지** · 서버 재시작 시 세션 소실(재로그인)·ERB 템플릿 캐시(재시작 필수)
- IAB 브라우저는 파일 선택 미지원 — 업로드 검증은 페이지 컨트롤러 data 속성 URL로 fetch(실제 JS와 동일 경로) · IAB 버튼 클릭 타임아웃 시 form.requestSubmit 경로

## 게이트(최종)

- 전체: **843 runs / 3,556 assertions / 0 failures** · RuboCop 0(195 files) · Brakeman 0 · bundler-audit 0 · importmap 0 · zeitwerk OK

## 이관

- **첫 실제 발행 시 권한 실측**(`instagram_business_content_publish` 미부여 시 Meta 앱 권한 안내가 화면에 표시됨 — PUB-004 메시지)
- 개발 DB `db:migrate`(post_drafts 표 — 추가 전용)·운영 배포 절차가 운영 DB에 자동 생성
- 비율(4:5~1.91:1)은 서버 미검증 — 인스타 오류 메시지로 안내(컨테이너 ERROR → temporary 재발행)
- 사진 재업로드·순서 변경·개별 삭제는 v1 미지원(새 초안으로) — 운영 피드백 시 검토
- uploads 디렉터리의 서버 백업 커버리지(현재 SQLite 4종만) — 백로그
- IAB 버튼 클릭 제한은 검증 도구 한계(실브라우저 클릭은 중첩 폼 결함 수정으로 정상 경로)

## 실사용 피드백 수정(2026-12-29 — 첫 실사용: 사진 3장·실제 캡션 생성 성공 후)

| # | 피드백 | 수정 |
|:---|:---|:---|
| 1 | 사진 3장 업로드 완료인데 "0/10장"(캡션 생성 뒤에야 3/10장) | 카운터를 Stimulus target으로 — 업로드 성공 시마다 "N/10장" 실시간 갱신(브라우저 실측: 0/10장→1/10장) |
| 2 | 캡션 textarea 고정 높이 — 긴 글 잘림 | auto_grow_controller 신규 — connect+input마다 scrollHeight 확장(상한 600px)·설명·메모에도 적용 |
| 3 | 캡션 없을 때 빈 편집칸+[수정 저장] 활성 → 혼란 | caption.blank?면 textarea 대신 안내 문구(편집칸 숨김)·[수정 저장]은 캡션 없을 때 "설명 저장" 라벨·update에서 빈 초안의 caption 파라미터 무시(방어 테스트 1건) |

- 브라우저 재실측 함정 기록: IAB에서 change 이벤트 합성은 미동작 — 이 액션은 **이벤트명 생략형이라 input 요소 기본 이벤트인 input**으로 동작(실사용은 사진 선택 시 브라우저가 input+change 동시 발사라 무관)·페이지 로드 직후 dispatch는 Stimulus 미연결 시점이라 무동작(2초 대기 필요 — 실사용자는 무관)
