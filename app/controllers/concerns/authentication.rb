module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :require_login
    helper_method :current_operator, :logged_in?
  end

  private

  def require_login
    return if logged_in?

    # 관리자가 아직 없으면 최초 설정 화면으로 보낸다(SEC-001·002, F1).
    # 이 조회는 미로그인 요청에서만 실행된다.
    if Operator.none?
      redirect_to new_setup_path
    else
      redirect_to login_path, alert: "로그인이 필요합니다."
    end
  end

  def current_operator
    @current_operator ||= Operator.find_by(id: session[:operator_id]) if session[:operator_id]
  end

  def logged_in?
    current_operator.present?
  end

  def log_in(operator)
    reset_session
    session[:operator_id] = operator.id
    operator.touch(:last_logged_in_at)
  end

  def log_out
    reset_session
  end
end
