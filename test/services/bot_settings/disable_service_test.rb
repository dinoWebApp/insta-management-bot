require "test_helper"

class BotSettings::DisableServiceTest < ActiveSupport::TestCase
  setup do
    @setting = BotSetting.current
  end

  test "끄면 enabled가 false가 되고 auto_stopped_at은 보존된다 (RPL-010 — 수동 끄기와 자동 정지 구분)" do
    stopped_at = 2.hours.ago.change(usec: 0)
    @setting.update!(enabled: true, auto_stopped_at: stopped_at)

    result = BotSettings::DisableService.new(setting: @setting).call

    assert result.ok?
    assert_equal [], result.reasons
    assert_not @setting.reload.enabled?
    assert_equal stopped_at, @setting.auto_stopped_at   # 계정 제한 자동 정지 표시는 건드리지 않는다
  end

  test "이미 꺼져 있어도 멱등하게 성공한다" do
    @setting.update!(enabled: false)

    result = BotSettings::DisableService.new(setting: @setting).call

    assert result.ok?
    assert_not @setting.reload.enabled?
  end
end
