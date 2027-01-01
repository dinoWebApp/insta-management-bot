Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  # 로그인 필요 없는 화면(SEC-001·002) — 최초 설정·로그인만
  resource :setup, only: %i[new create]
  resource :session, only: %i[new create destroy]
  get "login", to: "sessions#new", as: "login"
  delete "logout", to: "sessions#destroy", as: "logout"

  # 로그인 필요 화면 — ApplicationController가 로그인을 기본 요구한다(SEC-001)
  resource :instagram_connection, only: %i[show create destroy]
  post "instagram_connection/check", to: "instagram_connections#check", as: :check_instagram_connection

  # 말투 학습 — 연결 화면의 '다시 학습' 버튼(LRN-006). 화면은 연결 화면 안에 있다(9.5)
  resource :tone_learning, only: :create

  # 대시보드(F7) — 로그인 직후 첫 화면(9.2). 승인 대기 함의 '승인하고 발송'(RPL-001)
  root "dashboards#show"
  # 대시보드 부분 갱신용 프레임 경로 — SW 복원 대상("/")과 분리한다(9.2). 같은 show 액션을 렌더한다.
  get "dashboard_live", to: "dashboards#show", as: :dashboard_live
  post "dashboards/approve_all", to: "dashboards#approve_all", as: :dashboards_approve_all

  # 댓글함(F8) — 목록 + 행 작업(상태 전이 POST, RPL-001~003·011~013).
  # 단수 resource에는 index가 없어 목록만 get으로 두고, 행 작업은 댓글 id(:id)를 받는 POST로 둔다.
  get "comment_inbox", to: "comment_inboxes#index", as: :comment_inbox
  # 일괄 승인 발송(RPL-001) — 현재 필터 조건의 승인 대기 목록만 대상(대시보드 전체 승인과 별개)
  post "comment_inbox/approve_all", to: "comment_inboxes#approve_all", as: :approve_all_comment_inbox
  %w[approve revise reject manual regenerate delete_posted retry_send].each do |action|
    post "comment_inbox/:id/#{action}", to: "comment_inboxes##{action}", as: "#{action}_comment_inbox"
  end

  # 답방 도우미(9.6) — 목록 + 완료 표시·해제(POST 본문으로 username — 아이디 닷(.) 세그먼트 문제 회피)
  get "reciprocal_visits", to: "reciprocal_visits#index", as: :reciprocal_visits
  post "reciprocal_visits", to: "reciprocal_visits#create"
  post "reciprocal_visits/undo", to: "reciprocal_visits#undo", as: :undo_reciprocal_visits

  # 봇 설정(F9) — 표시·수정 + 봇 켜기·끄기(RPL-014·LRN-005)
  resource :bot_settings, only: %i[show update] do
    member do
      post :enable
      post :disable
    end
  end

  # 게시글 생성(F10) — 초안 목록·작성·수정 + 행 작업(사진 추가·초안 생성·발행 — PUB-001)
  # 컨트롤러는 병렬 웨이브 C가 구현한다(라우트만 등록된 상태).
  resources :post_drafts, only: %i[index new create edit update destroy] do
    member do
      post :add_image
      post :generate_caption
      post :publish
      post :schedule
      post :cancel_schedule
    end
  end

  # 초안 사진 공개 서빙(F10) — Instagram 컨테이너 생성이 이 URL을 직접 읽는다.
  # SEC-001 유일 예외 경로(로그인 불필요) — 방어선은 image_token(32hex 비추측성).
  get "uploads/:image_token/:n", to: "uploads#show", as: :draft_image
end
