# 봇 끄기 — 운영자의 수동 끄기다. 계정 제한 자동 정지(RPL-010)와 구분하기 위해 auto_stopped_at은
# 건드리지 않는다(자동 정지 표시는 auto_stopped_at로만 판단 — PRD F9).
class BotSettings::DisableService
  Result = Data.define(:ok, :reasons) do
    def ok? = ok
  end

  def initialize(setting:)
    @setting = setting
  end

  def call
    @setting.update!(enabled: false)
    Result.new(ok: true, reasons: [])
  end
end
