# 플랜 — 게시글 작성 플로우 한 화면 통합(2026-12-29)

- 모드: 절약(lite) · 규모: **Fast** · 배치 이름: 작성 플로우 통합

## 요청(운영 실사용)

새 초안 만들기에서 설명·메모 입력 → [초안 만들기] → (화면 전환) → 사진 업로드 → [초안 생성] — **3단계로 나뉜 프로세스를 한 화면에서 한 번에 처리**하게.

## 설계

1. **new.html.erb를 단일 화면으로**: 사진 선택(multiple·Stimulus 업로드 UI — 장별 상태·썸네일·카운터) + 사진 설명(필수) + 참고 메모 + **[초안 만들고 생성]** 버튼 하나.
2. **JS 오케스트레이션**(신규 컨트롤러 post_draft_create_controller.js 또는 기존 upload 컨트롤러 확장 — 구조 보고 선택):
   - 제출 가로챔 → 검증(설명 비었으면 인라인 안내·사진 0장이면 경고 후 진행 — 편집 화면에서 추가 가능)
   - ① fetch POST create(JSON) → {id, add_image_url, generate_caption_url, edit_url}
   - ② 사진 한 장씩 순차 add_image(장별 상태·실패는 표시 후 계속)
   - ③ generate_caption POST → **edit 화면으로 이동**(편집 화면이 "초안 생성 중" 배지+안내 표시 — 캡션은 새로고침 시 반영, 기존 UX)
3. **컨트롤러**: create에 JSON 분기 추가(render json: {id, add_image_url: add_image_post_draft_path(draft), generate_caption_url: ..., edit_url: edit_post_draft_path(draft)}) — 비-JS 폼 제출은 기존 HTML 리다이렉트 유지(점진적 강화).
4. **edit.html.erb·기존 로직 무변경**(이미 구현된 3건 UX 수정 포함 유지).
5. **테스트**: create JSON 분기(응답에 4개 URL)·기존 HTML 리다이렉트 회귀.

## 검증

- 스코프: 컨트롤러 테스트·RuboCop → 게이트(전체·Brakeman) → **브라우저 실측**(3100: 사진 선택→버튼 한 번→업로드·생성 자동 진행→편집 화면 도달 확인 — IAB 파일 선택 제한은 change/input 이벤트 합성으로 실측·Stimulus 연결 2초 대기)
