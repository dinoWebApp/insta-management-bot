require "test_helper"

class BotSettingTest < ActiveSupport::TestCase
  teardown { WebMock.reset! }

  test "기본값으로 생성된다" do
    # 11.1
    setting = BotSetting.current

    assert_equal false, setting.enabled
    assert_equal "auto", setting.mode
    assert_equal 1, setting.collection_interval_minutes
    assert_equal 30, setting.target_post_days
    assert_equal 24, setting.reply_validity_hours
    assert_equal 20, setting.hourly_send_limit
    assert_equal 500, setting.reply_max_length
    assert_equal "glm-5.3-flash", setting.ai_model
    assert_equal "[]", setting.blocked_usernames
    assert_equal "[]", setting.blocked_keywords
  end

  test "수집 주기 1~15분 범위를 지킨다" do
    # F9 — 11.1
    setting = BotSetting.current
    assert setting.update(collection_interval_minutes: 1)
    assert setting.update(collection_interval_minutes: 15)
    assert_not setting.update(collection_interval_minutes: 0)
    assert_not setting.update(collection_interval_minutes: 16)
  end

  test "대상 기간 7~90일 범위를 지킨다" do
    # F9
    setting = BotSetting.current
    assert setting.update(target_post_days: 7)
    assert setting.update(target_post_days: 90)
    assert_not setting.update(target_post_days: 6)
    assert_not setting.update(target_post_days: 91)
  end

  test "답글 유효 시간 1~72시간 범위를 지킨다" do
    # F9
    setting = BotSetting.current
    assert setting.update(reply_validity_hours: 1)
    assert setting.update(reply_validity_hours: 72)
    assert_not setting.update(reply_validity_hours: 0)
    assert_not setting.update(reply_validity_hours: 73)
  end

  test "시간당 발송 상한 1~100건 범위를 지킨다" do
    # F9
    setting = BotSetting.current
    assert setting.update(hourly_send_limit: 1)
    assert setting.update(hourly_send_limit: 100)
    assert_not setting.update(hourly_send_limit: 0)
    assert_not setting.update(hourly_send_limit: 101)
  end

  test "답글 최대 길이 50~1000자·말투 가이드 2000자 이하 범위를 지킨다" do
    # F9
    setting = BotSetting.current
    assert setting.update(reply_max_length: 50)
    assert setting.update(reply_max_length: 1000)
    assert_not setting.update(reply_max_length: 49)
    assert_not setting.update(reply_max_length: 1001)
    setting.reload   # 실패한 update가 메모리에 남긴 값을 버린다
    assert setting.update(tone_guide: "가" * 2000)
    assert_not setting.update(tone_guide: "가" * 2001)
  end

  test "mode는 auto·approval만, ai_model은 허용 모델만 저장한다" do
    # F9
    setting = BotSetting.current
    %w[auto approval].each do |mode|
      assert setting.update(mode: mode)
    end
    assert_not setting.update(mode: "manual")
    setting.reload   # 실패한 update가 메모리에 남긴 값을 버린다
    %w[glm-5.3-flash glm-5.3 glm-5.4].each do |model|
      assert setting.update(ai_model: model)
    end
    assert_not setting.update(ai_model: "gpt-4o")
  end

  test "설정은 1행이고 current는 같은 행을 돌려준다" do
    # 11.1 — 1행 보장
    first = BotSetting.current
    second = BotSetting.current

    assert_equal first.id, second.id
    assert_raises(ActiveRecord::RecordNotUnique) do
      BotSetting.new(singleton_key: first.singleton_key).save!(validate: false)   # DB 유니크 제약
    end
  end

  test "stop!은 봇을 끄고 bot_on?은 enabled를 따른다" do
    # ACC-005
    setting = BotSetting.current
    setting.update!(enabled: true)
    assert setting.bot_on?

    setting.stop!
    assert_not setting.enabled?
    assert_not setting.bot_on?
  end

  test "stop!은 자동 정지 시각을 기록한다 (RPL-010·11.1)" do
    setting = BotSetting.current
    setting.update!(enabled: true, auto_stopped_at: nil)

    setting.stop!

    assert_not setting.enabled?
    assert_not_nil setting.reload.auto_stopped_at   # 계정 제한·연결 끊김 자동 정지 표시
  end

  test "차단 사용자 목록은 @ 제거·소문자로 정규화된다" do
    # F9 — 차단 목록
    setting = BotSetting.current
    setting.blocked_username_list = [ "@Spam", "spam", " Ad " ]
    setting.save!

    assert_equal [ "spam", "ad" ], setting.reload.blocked_username_list
  end

  test "차단 키워드 목록은 공백만 제거하고 중복을 없앤다" do
    # F9
    setting = BotSetting.current
    setting.blocked_keyword_list = [ "광고", "광고 " ]
    setting.save!

    assert_equal [ "광고" ], setting.reload.blocked_keyword_list
  end

  test "차단 목록이 문자열 배열이 아니면 저장 실패한다" do
    # F9
    setting = BotSetting.current
    setting.blocked_usernames = "[1, 2]"

    assert_not setting.valid?
    assert setting.errors[:blocked_usernames].present?
  end

  test "start_learning!·finish_learning!은 학습 상태를 running → succeeded로 바꾼다" do
    # 11.2 — 말투 학습 실행 상태(정상)
    setting = BotSetting.current
    finished_at = Time.zone.parse("2026-12-11 09:00")

    setting.start_learning!(at: 5.minutes.ago)
    assert_equal "running", setting.reload.learning_state
    assert_in_delta 5.minutes.ago, setting.learning_started_at, 1.second
    assert setting.learning_running?

    setting.finish_learning!(at: finished_at, post_count: 12)
    setting.reload
    assert_equal "succeeded", setting.learning_state
    assert_equal finished_at, setting.learned_at
    assert_equal 12, setting.learning_post_count
    assert_nil setting.learning_error_code
    assert_nil setting.learning_error_message
    assert_not setting.learning_running?
  end

  test "fail_learning!은 실패 코드·안내 문구를 남긴다" do
    # 11.2 — 실패 기록
    setting = BotSetting.current
    setting.start_learning!
    message = ToneLearnings::FAILURE_MESSAGES.fetch("ai_rate_limited")

    setting.fail_learning!(code: "ai_rate_limited", message: message)

    setting.reload
    assert_equal "failed", setting.learning_state
    assert_equal "ai_rate_limited", setting.learning_error_code
    assert_equal message, setting.learning_error_message
    assert_not setting.learning_running?
  end

  test "learning_stale?은 시작 뒤 10분을 넘으면 참이다(경계)" do
    # 11.2 — LEARNING_STALE_AFTER 경계
    setting = BotSetting.current
    setting.start_learning!(at: Time.current)

    assert_not setting.learning_stale?(at: Time.current)
    assert_not setting.learning_stale?(at: 9.minutes.from_now)      # 10분 안 — 아직 끊긴 것이 아니다
    assert setting.learning_stale?(at: 10.minutes.from_now + 1.second)
  end

  test "learning_display_state는 5종을 돌려준다" do
    # 9.5 · 11.2 — 화면 표시용 상태
    setting = BotSetting.current

    assert_equal "never", setting.learning_display_state   # 한 번도 실행하지 않음
    setting.start_learning!(at: Time.current)
    assert_equal "running", setting.learning_display_state
    assert_equal "interrupted", setting.learning_display_state(at: 11.minutes.from_now)   # 끊김
    setting.finish_learning!(at: Time.current, post_count: 1)
    assert_equal "succeeded", setting.learning_display_state
    setting.fail_learning!(code: "ai_response", message: "안내")
    assert_equal "failed", setting.learning_display_state
  end

  test "learning_state는 허용 값 밖을 저장할 수 없다" do
    # 11.2 — 검증
    setting = BotSetting.current
    setting.learning_state = "pending"

    assert_not setting.valid?
    assert setting.errors[:learning_state].present?
  end
end
