class SetupsController < ApplicationController
  skip_before_action :require_login, raise: false

  def new
    return redirect_to login_path, status: :see_other if Operator.exists?

    @operator = Operator.new
  end

  def create
    if Operator.exists?
      redirect_to login_path, status: :see_other
    elsif create_operator
      log_in(@operator)
      redirect_to root_path, notice: "관리자 계정을 만들었습니다.", status: :see_other
    else
      render :new, status: :unprocessable_entity
    end
  rescue ActiveRecord::RecordNotUnique
    redirect_to login_path, status: :see_other
  end

  private

  def create_operator
    @operator = Operator.new(operator_params)
    @operator.save
  end

  def operator_params
    params.expect(operator: [ :login_id, :password, :password_confirmation ])
  end
end
