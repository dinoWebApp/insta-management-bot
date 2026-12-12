# 봇 설정 화면(F9·9.4) — 설정 폼 저장과 봇 켜기·끄기. 값 검증은 BotSetting 모델 검증을 재사용하고,
# 봇 켜기 3조건(RPL-014·LRN-005)은 BotSettings::EnableService가 검사한다.
class BotSettingsController < ApplicationController
  before_action :set_setting

  # GET /bot_settings — 설정 폼(현재값) + 봇 켜기 조건 표시(9.4)
  def show
    @enable_reasons = BotSettings::EnableService.new(setting: @setting).check_reasons
  end

  # PATCH /bot_settings — 설정 저장. 변경은 저장 즉시 이후 수집·생성부터 적용된다(PRD F9).
  def update
    backlog_was = @setting.generate_backlog_replies?
    assign_form_attributes
    if @setting.save
      # 끔→켬 전환 시 '봇 꺼짐 기간'·'유효 시간 경과' 건너뜁 기록만 소거해 재평가한다(13.4·GEN-001·002).
      ReplyGenerations::ClearBacklogSkips.new.call if !backlog_was && @setting.generate_backlog_replies?
      redirect_to bot_settings_path, notice: "저장했습니다. 다음 수집·생성부터 적용됩니다.", status: :see_other
    else
      @enable_reasons = BotSettings::EnableService.new(setting: @setting).check_reasons
      flash.now[:alert] = "저장하지 못했습니다. 입력값을 확인해 주세요."
      render :show, status: :unprocessable_entity
    end
  end

  # POST /bot_settings/enable — 봇 켜기. 3조건 미충족 시 이유를 표시하고 켜지 않는다.
  def enable
    result = BotSettings::EnableService.new(setting: @setting).call
    if result.ok?
      redirect_to bot_settings_path, notice: "봇을 켰습니다.", status: :see_other
    else
      redirect_to bot_settings_path, alert: "봇을 켤 수 없습니다 — " + result.reasons.join(" "), status: :see_other
    end
  end

  # POST /bot_settings/disable — 봇 끄기(수동). 자동 정지 표시(auto_stopped_at)는 건드리지 않는다.
  def disable
    BotSettings::DisableService.new(setting: @setting).call
    redirect_to bot_settings_path, notice: "봇을 껐습니다.", status: :see_other
  end

  private

  def set_setting
    @setting = BotSetting.current
  end

  # 차단 목록은 textarea 한 줄 1건으로 받아 기존 blocked_*_list= 정규화(@ 제거·소문자·중복 제거)로 저장한다.
  # 섹션별 독립 폼(GEN-003) — 차단 키가 제출된 폼에서만 반영하고, 없으면 기존 값을 유지한다.
  def assign_form_attributes
    @setting.assign_attributes(setting_params)
    if setting_params.key?(:blocked_usernames)
      @setting.blocked_username_list = setting_params[:blocked_usernames].to_s.split("\n")
    end
    if setting_params.key?(:blocked_keywords)
      @setting.blocked_keyword_list = setting_params[:blocked_keywords].to_s.split("\n")
    end
  end

  def setting_params
    params.expect(bot_setting: [
      :mode, :collection_interval_minutes, :target_post_days, :reply_validity_hours,
      :hourly_send_limit, :reply_max_length, :tone_guide, :ai_model,
      :blocked_usernames, :blocked_keywords, :generate_backlog_replies
    ])
  end
end
