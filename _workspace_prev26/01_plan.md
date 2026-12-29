# 플랜 — 게시글 생성(초안 작성·승인·캐러셀 발행)(2026-12-29)

- 모드: 절약(lite) · 규모: **Full(병렬 배치)** · 배치 이름: 게시글 생성 F10
- 구성: **기반 직렬(Phase 1~2) → 병렬 3웨이브(Phase 3-P) → 통합·게이트(Phase 4·7·8)** — [user-prefers-parallel-batch]

## 운영 요청(확정)

- 사진(캐러셀) 업로드 + **사진 설명 텍스트(실제 단어)** 입력 → 수집된 기존 게시글 캡션들의 말투·어법으로 초안 생성 → 운영자 직접 수정 → 승인 시 캐러셀로 인스타 발행.
- **이미지 자동 추론(비전) 미사용 확정** — AI 입력은 사진 설명 텍스트+참고 메모+캡션 예시뿐(사진 파일을 AI에 보내지 않는다).
- 공식 API 확인(2026-12-28): Instagram Login 방식 콘텐츠 발행 공식 지원 — 캐러셀 3단계(자식 컨테이너 `is_carousel_item=true` → `media_type=CAROUSEL` children → `media_publish`), JPEG만·공개 URL 필수·8MB·비율 4:5~1.91:1·10장·50건/24h. 컨테이너는 FINISHED 상태 폴링 후 발행.

## 파형 1(기반·직렬) — 저장·업로드·클라이언트

1. **마이그레이션 1개** `post_drafts`: `image_token`(string·유니크 — SecureRandom.hex(16))·`description`(text·null:false)·`memo`(text)·`caption`(text)·`caption_history`(JSON·기본 [])·`status`(string·null:false·기본 "draft")·`images_count`(integer·null:false·기본 0)·`failure_kind`·`failure_message`(string)·`published_at`(datetime)·timestamps. 상태: draft→generating→draft(생성 완료)→approved→publishing→published / failed(실패는 approved 또는 draft로 복귀 가능하게 사유 보존 — 재발행 버튼용).
2. **모델** `PostDraft` — 상태 전이 메서드(`mark_generating!`·`apply_caption!`(history push)·`approve!`·`mark_publishing!`·`mark_published!`(성공 응답 후에만 — PUB-002)·`fail!(kind, message)`)·이미지 경로 헬퍼(`image_path(n)`·`image_url(n)` — `Rails.configuration.x.public_base_url` 사용)·삭제 시 파일 정리.
3. **업로드 저장소** `PostDrafts::ImageStore`(service) — 저장 위치 `Rails.root/storage/uploads/<image_token>/<n>.jpg`(Docker 볼륨 `insta-management_bot_storage`에 포함되어 배포 간 유지). 검증: 확장자·MIME jpeg + **매직바이트 FF D8** + 8MB + 장수 1~10. Active Storage 미사용(Batch A 결정 유지). **iOS 대응**: 파일 input은 `accept="image/jpeg"`로 HEIC→JPEG 자동 변환 유도, 비-JPEG는 "JPEG만 가능합니다" 안내.
4. **공개 서빙 라우트** — `get "uploads/:image_token/:n", to: "uploads#show", as: :draft_image`(공개 — SEC-001 유일 예외 경로, 토큰 32hex 비추측성·Instagram 크롤러가 읽어야 함) + `config/environments/*.rb`에 `config.x.public_base_url`(운영: https://insta-bot-poc.veloloop.kr·개발/테스트: http://localhost:3xxx). send_file+Cache-Control public.
5. **Instagram::Client 발행 메서드** — `media_container(image_url:, is_carousel_item:)`·`carousel_container(children:)`·`media_status(creation_id)`·`media_publish(creation_id)` + 오류 계층 확장(`PublishPermissionError` — 권한/코드 10 계열·`PublishRateLimitError` — 50건/24h·기존 Transient 재분류). **routes.rb 공유 파일** — 기반에서 1회 정의(게시글 작성 라우트+업로드 라우트).
6. **사이드바 내비** — "게시글 작성" 항목(기반에서 추가).

## 파형 2~3(병렬 3웨이브) — 파일 소유권 분리

- **A웨이브(초안 생성)**: `PostDrafts::GenerateCaptionService`(최근 캡션 10개를 `instagram_posts.caption`에서 예시로+description+memo → Z.ai chat_json·reasoning high·가드: 2,200자 초과 시 1회 재생성→실패 GEN-007 준용·해시태그는 예시 패턴 유지 지시) + `GeneratePostCaptionJob`(비동기 — reasoning high 생성이 100초 넘기 때문, RegenerateReplyJob 패턴) + 테스트(stub_z_ai).
- **B웨이브(발행)**: `PostDrafts::PublishService`(승인 가드 PUB-001·연결 가드 ACC-005 준용 — error면 중단·자식 컨테이너 순차 생성→캐러셀/단일 컨테이너→FINISHED 폴링(5초·최대 24회)→media_publish→**성공 응답 확인 후에만 published**(PUB-002)·실패 시 kind 분류: 권한=재시도 불가+Meta 안내 문구·한도=재시도 불가·일시=재시도 가능) + `PublishPostDraftJob` + 테스트(WebMock 발행 엔드포인트 스텁 확장 — `stub_instagram`).
- **C웨이브(화면)**: `PostDraftsController`(index·new·create·edit·update·generate_caption·publish·retry_publish·destroy — 액션 10줄 이내·잡 큐잉+서비스 호출만) + 뷰(index 목록: 상태 배지(작성 중/생성 중/승인 대기/발행 중/발행 완료/실패+사유)·썸네일·캡션 미리보기·행 작업 / new·edit 폼: 사진 file input(multiple·accept image/jpeg)·사진 설명·참고 메모·캡션 편집·[초안 생성][다시 생성][승인·업로드](submit capture confirm)·[다시 발행]) + 컨트롤러·뷰 테스트. 폼은 앱 카드 파셜+UI Bowl 작성 패턴(포스타입 — 항목 세로 스택·하단 액션). **업로드는 한 장씩 순차 요청**(모바일 네트워크에서 대형 단일 multipart가 프록시 타임아웃(100초)에 걸릴 수 있음 — 2026-12-13 504 실측 준용): Stimulus 컨트롤러가 사진 선택 즉시 한 장씩 POST(create에서 draft 생성 후 `add_image` member 라우트)·장별 업로드 상태 표시·실패한 장만 재시도. 캐러셀 순서 = 선택 순서(업로드 완료 순).
- **공유 파일**: config/routes.rb·사이드바·`Instagram::Client`·오류 계층·config.x — **전부 파형 1에서 1회 처리**, 병렬 웨이브는 자기 도메인 파일만 손대게 소유권 분리.

## 상태 모델(PRD 8장 확장)

draft(작성 중) → generating(초안 생성 중) → draft(초안 완료·수정 가능) → approved(승인) → publishing(발행 중) → published(발행 완료) / 실패: approved→failed·draft→failed(사유·재시도 가능 여부 표시, 재시도 가능이면 approved로 복귀 후 재발행).

## 규칙(PRD 19장 신규 PUB 접두어)

PUB-001 발행은 운영자 승인 후에만 · PUB-002 성공 응답 확인 전 '발행 완료' 표시 금지(RPL-007 준용) · PUB-003 연결 오류 시 발행 중단(ACC-005 준용) · PUB-004 실패는 사유·재시도 가능 여부 기록(권한·한도는 재시도 불가) · PUB-005 이미지 JPEG 1~10장·8MB 이하 · PUB-006 발행은 50건/24h 한도 내.

## PRD 갱신(오케스트레이터)

F10(기능)·9.7(게시글 작성 화면)·8장(드래프트 상태)·10.1.1(발행 API 사양·컨테이너 3단계·FINISHED 폴링)·11.5(post_drafts)·12장(공개 서빙·SEC-001 예외 경로)·15장(로드맵 F10)·19장(PUB-001~006) — 파형 시작 전 오케스트레이터가 직접 반영.

## 테스트(전 웨이브 — 외부 호출은 전부 가짜·PRD 12.6)

- ImageStore: JPEG 매직바이트·용량·장수·토큰 경로·정리
- 업로드 라우트: **비로그인 200**(공개)·비추측성 토큰·없는 토큰 404
- Client: 컨테이너·status·publish 스텁·오류 분류(권한/한도/일시)
- 생성: stub_z_ai·가드(2,200자)·history push
- 발행: 상태 전이 체인·FINISHED 폴링·실패 kind 분류·PUB-001(미승인 발행 금지)·PUB-002(성공 전 published 금지)·PUB-003(연결 오류 중단)
- 컨트롤러: SEC-001(게시글 화면은 로그인 필수 — 업로드 공개 경로만 예외)·액션별 플래시·승인 confirm
- 시간 관련 travel_to 고정

## 리뷰·게이트·검증

- 통합(Phase 4) → Reviewer-lite 리뷰 루프 → 게이트(전체 테스트·RuboCop·Brakeman·bundler-audit·importmap) → 실행 검증(3100 테스트 서버: 업로드→초안(가짜 Z.ai)→승인→발행(가짜 Instagram) 체인·seed 재실행) → 배포 후 **첫 실제 발행은 운영자**(권한 오류 시 Meta 앱 권한 안내)
- 이관 예상: 첫 발행 권한 실측·비율 검증(서버 미검증 — Instagram 오류 표시로 대응)·Docker 볼륨 내 uploads 백업(백업 스크립트에 uploads 디렉터리 추가 여부)

## 파일 소유권 요약

| 웨이브 | 소유 파일 |
|:---|:---|
| 기반 | 마이그레이션·post_drafts 모델·ImageStore·uploads 컨트롤러·Instagram::Client·오류 계층·routes·사이드바·environments |
| A | app/services/post_drafts/generate_caption_service.rb·generate_post_caption_job.rb·테스트 |
| B | app/services/post_drafts/publish_service.rb·publish_post_draft_job.rb·테스트 |
| C | post_drafts_controller.rb·post_drafts 뷰·테스트 |
| 공유(기반에서 1회) | routes·사이드바·Client·오류 계층·config.x·fixtures(post_drafts.yml 빈 파일) |
