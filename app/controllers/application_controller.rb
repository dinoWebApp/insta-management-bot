class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # 이 컨트롤러를 상속한 모든 컨트롤러는 기본적으로 로그인을 요구한다(SEC-001).
  # 로그인 없이 쓸 화면(최초 설정·로그인)만 각 컨트롤러에서 skip_before_action :require_login 로 제외한다.
  include Authentication
end
