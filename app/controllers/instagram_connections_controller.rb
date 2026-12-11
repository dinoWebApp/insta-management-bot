class InstagramConnectionsController < ApplicationController
  before_action :set_screen, only: %i[show create]
  before_action :set_connection, only: %i[destroy]

  # GET /instagram_connection — 연결 상태·검사 결과·토큰 등록 폼
  def show
    @auto_refresh_seconds = 3 if params[:checking] == "1" # '지금 확인' 직후 1회 자동 새로고침
  end

  # POST /instagram_connection — 토큰을 받아 검사 잡에 넘긴다(ACC-002). 외부 API 호출은 잡 안에서만 한다.
  def create
    token = token_param
    check = InstagramConnectionCheck.build_for_token(token)
    if token.blank? || !check.save
      flash.now[:alert] = token.blank? ? "액세스 토큰을 입력해 주세요." : check.errors.full_messages.join(" ")
      render :show, status: :unprocessable_entity
    else
      VerifyConnectionJob.perform_later(check.id)
      redirect_to instagram_connection_path, notice: "연결을 검사하고 있습니다. 잠시 후 결과가 표시됩니다.", status: :see_other
    end
  end

  # POST /instagram_connection/check
  def check
    CheckInstagramConnectionJob.perform_later
    redirect_to instagram_connection_path(checking: "1"), notice: "연결을 확인하고 있습니다. 잠시 후 결과가 표시됩니다.", status: :see_other
  end

  # DELETE /instagram_connection
  def destroy
    InstagramConnections::DisconnectService.new(connection: @connection).call
    redirect_to instagram_connection_path, notice: "인스타그램 연결을 해제했습니다. 봇을 멈췄습니다.", status: :see_other
  end

  private

  def set_screen
    InstagramConnectionCheck.fail_stale_running!   # 끊겨서 '검사 중'으로 남은 검사를 실패로 마감한다(10.3)
    @connection = InstagramConnection.current
    @connection_status = @connection&.computed_status   # 저장된 status가 아닌 지금 판정값을 화면에 넘긴다(8.2)
    @latest_check = InstagramConnectionCheck.latest.first
    @tone_summary = ToneLearnings::SummaryQuery.new(connection: @connection).call # 말투 학습 구역(9.5)
    @collection_status = CommentCollections::StatusQuery.new(connection: @connection).call # 댓글 수집 구역(9.5)
  end

  def set_connection
    @connection = InstagramConnection.current
    if @connection.nil?
      redirect_to instagram_connection_path, alert: "연결된 인스타그램 계정이 없습니다.", status: :see_other
    end
  end

  def token_param
    params.expect(instagram_connection_check: [ :access_token ])[:access_token].to_s.strip
  end
end
