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

  # 임시 루트 — 대시보드(F7)는 4단계 배치에서 연결한다.
  root "instagram_connections#show"
end
