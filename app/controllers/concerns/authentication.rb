module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :require_login
    helper_method :current_operator, :logged_in?
  end

  private

  def require_login
    redirect_to login_path, alert: "로그인이 필요합니다." unless logged_in?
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
