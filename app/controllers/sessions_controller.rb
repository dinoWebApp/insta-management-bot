class SessionsController < ApplicationController
  skip_before_action :require_login, raise: false

  rate_limit to: 10, within: 3.minutes,
             by: -> { params.dig(:session, :login_id).to_s.strip.downcase },
             name: "login-attempts",
             with: -> {
               flash.now[:alert] = "로그인 시도가 너무 많습니다. 3분 뒤 다시 시도해 주세요."
               render :new, status: :too_many_requests
             },
             only: :create

  def new
    redirect_to root_path, status: :see_other if logged_in?
  end

  def create
    session_params = params.expect(session: [ :login_id, :password ])
    operator = Operator.find_by(login_id: normalize_login_id(session_params[:login_id]))

    if operator&.authenticate(session_params[:password].to_s)
      log_in(operator)
      redirect_to root_path, notice: "로그인했습니다.", status: :see_other
    else
      flash.now[:alert] = "로그인 ID 또는 비밀번호가 올바르지 않습니다."
      render :new, status: :unprocessable_entity
    end
  end

  def destroy
    log_out
    redirect_to login_path, notice: "로그아웃했습니다.", status: :see_other
  end

  private

  def normalize_login_id(value)
    value.to_s.strip.downcase
  end
end
