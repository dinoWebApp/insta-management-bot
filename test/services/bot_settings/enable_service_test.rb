require "test_helper"

class BotSettings::EnableServiceTest < ActiveSupport::TestCase
  setup do
    InstagramConnection.delete_all
    ToneExample.delete_all
    @setting = BotSetting.current
    @setting.update!(enabled: false, auto_stopped_at: 2.hours.ago, tone_guide: nil)
  end

  # credentials z_ai.api_key를 임시로 바꾼다(Rails 8.1 credentials.dig는 별도 캐시를 쓰므로 재구성이 필요하다).
  def with_z_ai_key(key)
    original = Rails.application.credentials.config[:z_ai]
    Rails.application.credentials.config[:z_ai] = { api_key: key }
    Rails.application.credentials.instance_variable_set(:@options, nil)
    yield
  ensure
    Rails.application.credentials.config[:z_ai] = original
    Rails.application.credentials.instance_variable_set(:@options, nil)
  end

  # 3조건(연결 active + AI 키 + 학습 예시)을 모두 충족시킨다.
  def satisfy_all_conditions
    create_connection!
    CollectionTestData.create_example_pair!
  end

  include CollectionTestData

  test "3조건이 모두 충족하면 켜고 auto_stopped_at을 해제한다 (RPL-014·RPL-010)" do
    with_z_ai_key("fake-zai-key") do
      satisfy_all_conditions
      @setting.update!(auto_stopped_at: 2.hours.ago)   # 계정 제한 자동 정지 표시가 남아 있는 상태

      result = BotSettings::EnableService.new(setting: @setting).call

      assert result.ok?
      assert_equal [], result.reasons
      assert @setting.reload.enabled?
      assert_nil @setting.auto_stopped_at   # RPL-010 자동 정지 표시 제거
    end
  end

  test "연결이 없으면 켜지 않고 연결 이유를 돌려준다 (RPL-014 조건①)" do
    with_z_ai_key("fake-zai-key") do
      CollectionTestData.create_example_pair!

      result = BotSettings::EnableService.new(setting: @setting).call

      assert_not result.ok?
      assert_not @setting.reload.enabled?
      assert_equal 1, result.reasons.size
      assert_match(/인스타그램 연결이 정상이 아닙니다/, result.reasons.first)
    end
  end

  test "연결이 오류 상태면 켜지 않는다 (RPL-014 조건①·ACC-005)" do
    with_z_ai_key("fake-zai-key") do
      create_connection!(last_error_code: "190", last_error_message: "토큰이 유효하지 않습니다")
      CollectionTestData.create_example_pair!

      result = BotSettings::EnableService.new(setting: @setting).call

      assert_not result.ok?
      assert_not @setting.reload.enabled?
    end
  end

  test "AI 키가 등록되어 있지 않으면 켜지 않고 키 이유를 돌려준다 (RPL-014 조건②)" do
    with_z_ai_key(nil) do
      satisfy_all_conditions

      result = BotSettings::EnableService.new(setting: @setting).call

      assert_not result.ok?
      assert_not @setting.reload.enabled?
      assert_equal 1, result.reasons.size
      assert_match(/Z\.ai API 키가 등록되어 있지 않습니다/, result.reasons.first)
    end
  end

  test "학습 예시와 말투 가이드가 모두 없으면 켜지 않고 학습 이유를 돌려준다 (RPL-014 조건③·LRN-005)" do
    with_z_ai_key("fake-zai-key") do
      create_connection!
      assert_nil @setting.tone_guide
      assert_not ToneExample.exists?

      result = BotSettings::EnableService.new(setting: @setting).call

      assert_not result.ok?
      assert_not @setting.reload.enabled?
      assert_equal 1, result.reasons.size
      assert_match(/말투 학습 예시와 말투 가이드가 없습니다/, result.reasons.first)
    end
  end

  test "말투 가이드만 있어도 조건③을 충족한다 (LRN-005 경계)" do
    with_z_ai_key("fake-zai-key") do
      create_connection!
      @setting.update!(tone_guide: "존댓말로 짧게 답한다")

      result = BotSettings::EnableService.new(setting: @setting).call

      assert result.ok?
      assert @setting.reload.enabled?
    end
  end

  test "학습 예시만 있어도 조건③을 충족한다 (LRN-005 경계)" do
    with_z_ai_key("fake-zai-key") do
      create_connection!
      CollectionTestData.create_example_pair!

      result = BotSettings::EnableService.new(setting: @setting).call

      assert result.ok?
    end
  end

  test "복수 조건이 미충족이면 이유를 모두 돌려준다 (RPL-014)" do
    with_z_ai_key(nil) do
      # 연결 없음 + 키 없음 + 학습 없음 — 3개 모두 미충족
      result = BotSettings::EnableService.new(setting: @setting).check_reasons

      assert_equal 3, result.size
      assert_match(/인스타그램 연결/, result[0])
      assert_match(/Z\.ai API 키/, result[1])
      assert_match(/말투 학습 예시와 말투 가이드/, result[2])
    end
  end

  test "check_reasons는 상태를 바꾸지 않는다 (9.4 — 화면 표시용)" do
    with_z_ai_key(nil) do
      service = BotSettings::EnableService.new(setting: @setting)
      service.check_reasons

      assert_not @setting.reload.enabled?
      assert_not_nil @setting.auto_stopped_at   # 건드리지 않는다
    end
  end
end
