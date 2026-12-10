# A3b 인스타그램 연결 화면(F2 · PRD 9.5) — 구현 보고

## 1. 생성한 파일

- `app/controllers/instagram_connections_controller.rb`
- `app/helpers/instagram_connections_helper.rb`
- `app/views/instagram_connections/show.html.erb`
- `app/views/instagram_connections/_status_notice.html.erb`
- `app/views/instagram_connections/_setup_guide.html.erb`
- `app/views/instagram_connections/_token_form.html.erb`
- `app/views/instagram_connections/_account_info.html.erb`
- `app/views/instagram_connections/_check_result.html.erb`

## 2. 동작 요약

- `show` — 연결 상태·검사 결과·토큰 등록 폼 렌더. `params[:refreshing] == "1"`이면 3초 자동 새로고침.
- `create` — 토큰 수집 → `InstagramConnectionCheck.build_for_token` 저장 실패/빈 토큰은 422 + flash.now alert, 성공 시 `VerifyConnectionJob.perform_later` 후 303(ACC-002, 외부 API는 잡 안에서만).
- `refresh` — `RefreshInstagramTokenJob.perform_later` 후 `?refreshing=1` 리다이렉트(303).
- `destroy` — 연결 없으면 303 + alert, 있으면 `InstagramConnections::DisconnectService`로 해제(봇 정지) 후 303.

화면 구역: ① 제목+상태 배지 ② 상태 안내 상자(error/refresh_failed/expiring — 색+텍스트) ③ 연결 전 빈 상태 안내 ④ 연결 절차 5단계 카드(공식 문서 링크) ⑤ 토큰 등록 카드(연결 전 "연결하기" / 후 "연결 교체", password_field·토큰 값 미재표시 SEC-004) ⑥ 계정 정보 행 목록(항목명 좌/값 우) + "지금 갱신"(보조)·"연결 해제"(붉은 윤곽+turbo_confirm) ⑦ 검사 결과 카드(3단계 세로 행, 상태 색+텍스트, 실패 단계 아래 오류 메시지, running 시 자동 새로고침 meta). 말투 학습 구역은 범위 밖이라 미생성.

헬퍼: `connection_status_text/class`(Tailwind 클래스 리터럴), `masked_token`, `check_step_status`(단계 분기 헬퍼), `last_refresh_text`. 자동 새로고침 meta는 `content_for :head`(running 2초 우선).

## 3. 자기 검증 결과

- `bin/rubocop app/controllers/instagram_connections_controller.rb app/helpers/instagram_connections_helper.rb` → `2 files inspected, no offenses detected`
- 렌더 확인(`bin/rails runner`, 미저장 객체):
  ```
  RENDER no_connection bytes=7351 token_leaked=false
  RENDER connected bytes=8855 token_leaked=false
  RENDER expiring bytes=7786 token_leaked=false
  RENDER error_failed bytes=9340 token_leaked=false
  RENDER running bytes=8741 token_leaked=false
  RENDER refreshing bytes=7609 token_leaked=false
  TEXT 연결된 인스타그램 계정이 없습니다=true 연결하기=true 연결 교체=true 지금 갱신=true 연결 해제=true 검사에 실패했습니다=true 자동으로 새로고침됩니다=true
  ```

## 4. 통합 요청 사항

- 없음(라우트는 이미 등록되어 있어 사용만 했다: `config/routes.rb` 11~12행).

## 5. 주의·미해결 사항

- 없음. 브리핑의 컨트롤러 코드를 그대로 사용했다. `running` 케이스는 연결이 nil인 상태에서도 검사 결과 카드만 렌더되는 것을 확인했다.
