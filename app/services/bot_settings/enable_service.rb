# 봇 켜기 — 봇 켜기 3조건(RPL-014·LRN-005)을 검증해 모두 충족할 때만 켠다(PRD F9).
# ① 인스타그램 연결이 정상(active) ② Z.ai API 키가 등록되어 있다 ③ 학습 예시 1쌍 이상 또는 말투 가이드 존재.
# 미충족 이유는 한국어 문구 배열로 돌려 화면에 그대로 표시한다(9.4).
class BotSettings::EnableService
  Result = Data.define(:ok, :reasons) do
    def ok? = ok
  end

  def initialize(setting:, now: Time.current)
    @setting = setting
    @now = now
  end

  # 켜기 실행 — 조건을 다시 검사한 뒤 충족하면 켠다. 켤 때 자동 정지 표시(auto_stopped_at)를 해제한다(11.1).
  def call
    reasons = check_reasons
    return Result.new(ok: false, reasons: reasons) if reasons.any?

    @setting.update!(enabled: true, auto_stopped_at: nil)
    Result.new(ok: true, reasons: [])
  end

  # 켜기 조건만 검사한다 — 화면(GET)에서 이유 표시·버튼 비활성 판정에 쓴다(9.4). 상태를 바꾸지 않는다.
  def check_reasons
    [].tap do |reasons|
      reasons << "인스타그램 연결이 정상이 아닙니다 — 연결 화면에서 확인해 주세요." unless connection_active?
      reasons << "Z.ai API 키가 등록되어 있지 않습니다 — 자격 증명(credentials)에 등록해 주세요." unless ZAi::Client.configured?
      reasons << "말투 학습 예시와 말투 가이드가 없습니다 — 말투 학습을 실행하거나 가이드를 작성해 주세요." unless tone_ready?
    end
  end

  private

  def connection_active?
    InstagramConnection.current&.computed_status == "active"
  end

  def tone_ready?
    ToneExample.exists? || @setting.tone_guide.present?
  end
end
