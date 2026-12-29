
## 플로우 한 화면 통합(2026-12-29 추가 — 실사용 피드백 "프로세스가 나눠져 있다")

- new.html.erb 단일 화면화: 사진 선택(장별 상태·썸네일·카운터)+사진 설명·메모+[초안 만들고 생성] 한 버튼 → JS 오케스트레이션(post_draft_create_controller 신규): create(JSON 분기)→사진 한 장씩 순차 업로드→generate_caption→edit 이동. 비-JS 폴백(HTML 리다이렉트) 유지.
- create JSON 계약: 성공 200 {id·add_image_url·generate_caption_url·edit_url} / 실패 422 {errors}.
- 브라우저 전 경로 실측: change 이벤트(실사용과 동일)로 파일 수집→버튼 한 번→create→3장 순차 업로드(서버 images=3·files 1~3.jpg)→generate→edit 이동("초안 생성 중" 배지)→스텁 캡션 잡→"작성 중"+캡션 반영+편집칸 표시.
- 검증 함정 기록: 이 액션은 이벤트명 생략형이라 input 요소 기본 이벤트(input)로 동작(change 합성은 무동작 — 실사용은 브라우저가 input+change 동시 발사라 무관)·페이지 로드 직후 dispatch는 Stimulus 미연결(2초 대 후 재시도)·SW/캐시가 이전 응답을 보여줄 수 있음(캐시 버스팅 쿼리로 확인).
