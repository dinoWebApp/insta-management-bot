require "test_helper"

class BotSettingsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Rails.cache.clear   # SEC-003 시도 제한 집계 초기화 — log_in_as도 create 액션을 거친다
    InstagramConnection.delete_all
    ToneExample.delete_all
    @setting = BotSetting.current
    @setting.update!(enabled: false, tone_guide: nil)
  end

  teardown do
    Rails.cache.clear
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

  # 켜기 3조건을 모두 충족시킨다(연결 active + AI 키 + 학습 예시 1쌍).
  def satisfy_all_conditions
    create_connection!
    CollectionTestData.create_example_pair!
  end

  include CollectionTestData

  # --- GET show (9.4) ---

  test "로그인 없이 show에 접근하면 로그인으로 보낸다 (SEC-001)" do
    get bot_settings_path
    assert_redirected_to login_path
  end

  test "로그인 상태면 설정 화면을 보여준다 (SEC-001·9.4)" do
    log_in_as
    get bot_settings_path
    assert_response :success
    assert_match "봇 설정", response.body
    assert_match "봇 운영", response.body
  end

  test "켜기 조건이 미충족이면 켜기 버튼이 비활성이고 이유 목록을 표시한다 (9.4·RPL-014)" do
    log_in_as   # 연결 없음 + 학습 없음 — 2개 미충족(키는 credentials에 있다고 가정하지 않고 아래에서 고정)
    with_z_ai_key(nil) do
      get bot_settings_path
      assert_response :success
      # 켜기 스위치가 비활성 버튼(track) + 비활성 라벨로 렌더된다(마크업 갱신 — 의미 동일)
      assert_select "button[disabled]"
      assert_match ">켜기</span>", response.body
      assert_match "인스타그램 연결이 정상이 아닙니다", response.body
      assert_match "Z.ai API 키가 등록되어 있지 않습니다", response.body
      assert_match "말투 학습 예시와 말투 가이드가 없습니다", response.body
    end
  end

  test "설정 폼 요소가 존재한다 (9.4)" do
    log_in_as
    get bot_settings_path
    assert_response :success
    assert_select "input[type=radio][name='bot_setting[mode]']"
    assert_select "input[type=number][name='bot_setting[collection_interval_minutes]']"
    assert_select "textarea[name='bot_setting[tone_guide]']"
    assert_select "textarea[name='bot_setting[blocked_usernames]']"
    assert_select "textarea[name='bot_setting[blocked_keywords]']"
    assert_select "input[type=radio][name='bot_setting[ai_model]']"
  end

  # --- PATCH update (F9) ---

  test "유효한 값을 저장하고 303으로 리다이렉트한다 (F9)" do
    log_in_as
    patch bot_settings_path, params: { bot_setting: {
      mode: "approval", collection_interval_minutes: 5, target_post_days: 60,
      reply_validity_hours: 48, hourly_send_limit: 30, reply_max_length: 300,
      tone_guide: "존댓말로 짧게 답한다", ai_model: "glm-5.4",
      blocked_usernames: "@Spam\nad", blocked_keywords: "광고\n광고"
    } }

    assert_redirected_to bot_settings_path
    assert_equal 303, response.status
    assert_equal "저장했습니다. 다음 수집·생성부터 적용됩니다.", flash[:notice]
    @setting.reload
    assert_equal "approval", @setting.mode
    assert_equal 5, @setting.collection_interval_minutes
    assert_equal 60, @setting.target_post_days
    assert_equal 48, @setting.reply_validity_hours
    assert_equal 30, @setting.hourly_send_limit
    assert_equal 300, @setting.reply_max_length
    assert_equal "존댓말로 짧게 답한다", @setting.tone_guide
    assert_equal "glm-5.4", @setting.ai_model
    assert_equal [ "spam", "ad" ], @setting.blocked_username_list   # @ 제거·소문자·중복 제거
    assert_equal [ "광고" ], @setting.blocked_keyword_list
  end

  # Phase 6-3 회귀(B1·GEN-003) — 섹션별 독립 폼 저장이 차단 목록을 덮지 않는다.
  test "모드만 PATCH하면 차단 목록이 유지된다 (B1·GEN-003)" do
    @setting.update!(blocked_username_list: [ "spam_user" ], blocked_keyword_list: [ "광고" ])

    log_in_as
    patch bot_settings_path, params: { bot_setting: { mode: "approval" } }

    assert_redirected_to bot_settings_path
    @setting.reload
    assert_equal "approval", @setting.mode
    assert_equal [ "spam_user" ], @setting.blocked_username_list
    assert_equal [ "광고" ], @setting.blocked_keyword_list
  end

  # Phase 6-3 회귀(B1) — 차단 목록 키가 제출되면 정규화해 갱신한다.
  test "차단 목록을 포함한 PATCH는 갱신한다 (B1)" do
    @setting.update!(blocked_username_list: [ "spam_user" ], blocked_keyword_list: [ "광고" ])

    log_in_as
    patch bot_settings_path, params: { bot_setting: {
      blocked_usernames: "@NewSpam", blocked_keywords: "홍보"
    } }

    assert_redirected_to bot_settings_path
    @setting.reload
    assert_equal [ "newspam" ], @setting.blocked_username_list
    assert_equal [ "홍보" ], @setting.blocked_keyword_list
  end

  test "수집 주기 0은 저장하지 못하고 422로 다시 그린다 (F9 범위 밖)" do
    log_in_as
    patch bot_settings_path, params: { bot_setting: { collection_interval_minutes: 0 } }

    assert_response :unprocessable_entity
    assert_match "저장하지 못했습니다", response.body
    assert_equal 1, @setting.reload.collection_interval_minutes   # 기본값 유지
  end

  test "답글 최대 길이 1001자는 저장하지 못한다 (F9·GEN-007 경계)" do
    log_in_as
    patch bot_settings_path, params: { bot_setting: { reply_max_length: 1001 } }

    assert_response :unprocessable_entity
    assert_equal 500, @setting.reload.reply_max_length
  end

  test "말투 가이드 2001자는 저장하지 못한다 (F9·2000자 상한 경계)" do
    log_in_as
    patch bot_settings_path, params: { bot_setting: { tone_guide: "가" * 2001 } }

    assert_response :unprocessable_entity
    assert_nil @setting.reload.tone_guide
  end

  test "permit 외 파라미터는 무시된다 — enabled는 update로 바꿀 수 없다 (RPL-001·014)" do
    log_in_as
    patch bot_settings_path, params: { bot_setting: { enabled: "true", mode: "auto", hourly_send_limit: 10 } }

    assert_redirected_to bot_settings_path
    assert_not @setting.reload.enabled?   # 켜기·끄기는 enable·disable 액션으로만
    assert_equal 10, @setting.hourly_send_limit
  end

  # --- POST enable (RPL-014) ---

  test "로그인 없이 enable은 로그인으로 보낸다 (SEC-001)" do
    post enable_bot_settings_path
    assert_redirected_to login_path
  end

  test "로그인 없이 disable은 로그인으로 보낸다 (SEC-001)" do
    post disable_bot_settings_path
    assert_redirected_to login_path
  end

  test "조건이 모두 충족하면 봇을 켠다 (RPL-014)" do
    log_in_as
    with_z_ai_key("fake-zai-key") do
      satisfy_all_conditions
      @setting.update!(auto_stopped_at: 1.hour.ago)

      post enable_bot_settings_path

      assert_redirected_to bot_settings_path
      assert_equal "봇을 켰습니다.", flash[:notice]
      assert @setting.reload.enabled?
      assert_nil @setting.auto_stopped_at   # RPL-010 표시 제거
    end
  end

  test "조건이 미충족이면 꺼진 상태를 유지하고 이유를 alert로 표시한다 (RPL-014)" do
    log_in_as   # 연결 없음
    with_z_ai_key("fake-zai-key") do
      CollectionTestData.create_example_pair!

      post enable_bot_settings_path

      assert_redirected_to bot_settings_path
      assert_match(/봇을 켤 수 없습니다/, flash[:alert])
      assert_match(/인스타그램 연결이 정상이 아닙니다/, flash[:alert])
      assert_not @setting.reload.enabled?
    end
  end

  # --- POST disable (RPL-010 — 수동 끄기) ---

  test "disable은 봇을 끄고 자동 정지 표시는 건드리지 않는다 (RPL-010)" do
    log_in_as
    stopped_at = 2.hours.ago.change(usec: 0)
    @setting.update!(enabled: true, auto_stopped_at: stopped_at)

    post disable_bot_settings_path

    assert_redirected_to bot_settings_path
    assert_equal "봇을 껐습니다.", flash[:notice]
    assert_not @setting.reload.enabled?
    assert_equal stopped_at, @setting.auto_stopped_at
  end

  # --- 내비·root (9.0 IA — 3-S 결선) ---

  test "로그인 상태에서 root가 대시보드를 보여준다 (9.0)" do
    log_in_as
    get root_path
    assert_response :success
  end

  test "헤더에 내비 4항목이 있다 (9.0 IA)" do
    log_in_as
    get bot_settings_path
    assert_response :success
    assert_select "nav[aria-label='주 메뉴']" do
      assert_select "a[href='#{root_path}']"
      assert_select "a[href='#{comment_inbox_path}']"
      assert_select "a[href='#{bot_settings_path}']"
      assert_select "a[href='#{instagram_connection_path}']"
    end
  end

  # --- 백로그 재평가(13.4·GEN-001·002 조건부 예외) ---

  # 기간 밖 건너뜁 기록 3행(봇 꺼짐 기간 2·유효 시간 경과 1) + 유지 대상 2행(숨김·삭제·운영자 댓글).
  def seed_backlog_comments
    reasons = ReplyGenerations::SKIP_REASONS
    post = create_post!
    [
      create_comment!(post: post, skip_reason: reasons[:bot_off_period], skip_at: Time.current),
      create_comment!(post: post, skip_reason: reasons[:bot_off_period], skip_at: Time.current),
      create_comment!(post: post, skip_reason: reasons[:validity_expired], skip_at: Time.current),
      create_comment!(post: post, skip_reason: reasons[:hidden_or_deleted], skip_at: Time.current),
      create_comment!(post: post, skip_reason: reasons[:owner_comment], skip_at: Time.current)
    ]
  end

  test "스위치를 끔에서 켬으로 저장하면 기간 밖 건너뜁 기록만 지워진다 (13.4·GEN-001·002)" do
    log_in_as
    rows = seed_backlog_comments

    patch bot_settings_path, params: { bot_setting: { generate_backlog_replies: "1" } }
    assert_redirected_to bot_settings_path

    expect_cleared = rows[0..2].map(&:id)
    expect_kept = rows[3..].map(&:id)
    assert InstagramComment.where(id: expect_cleared).pluck(:skip_reason).all?(&:nil?)
    assert InstagramComment.where(id: expect_cleared).pluck(:skip_at).all?(&:nil?)
    assert_equal [ ReplyGenerations::SKIP_REASONS[:hidden_or_deleted], ReplyGenerations::SKIP_REASONS[:owner_comment] ],
      InstagramComment.where(id: expect_kept).order(:id).pluck(:skip_reason)
  end

  test "스위치를 켬 상태로 유지 저장하면 건너뜁 기록을 소거하지 않는다 (13.4)" do
    @setting.update!(generate_backlog_replies: true)
    log_in_as
    rows = seed_backlog_comments

    patch bot_settings_path, params: { bot_setting: { generate_backlog_replies: "1" } }
    assert_redirected_to bot_settings_path

    assert_predicate rows.map(&:reload).map(&:skip_reason), :all?, "모든 건너뜁 기록이 유지되어야 한다"
  end

  test "스위치를 끔 상태로 저장하면 건너뜁 기록을 소거하지 않는다 (13.4)" do
    log_in_as
    rows = seed_backlog_comments

    patch bot_settings_path, params: { bot_setting: { generate_backlog_replies: "0" } }
    assert_redirected_to bot_settings_path

    assert_predicate rows.map(&:reload).map(&:skip_reason), :all?, "모든 건너뜁 기록이 유지되어야 한다"
  end

  test "저장 실패 시 건너뜁 기록을 소거하지 않는다 (13.4)" do
    log_in_as
    rows = seed_backlog_comments

    patch bot_settings_path, params: { bot_setting: { generate_backlog_replies: "1", collection_interval_minutes: 0 } }
    assert_response :unprocessable_entity

    assert_predicate rows.map(&:reload).map(&:skip_reason), :all?, "저장 실패 시 소거가 일어나지 않아야 한다"
  end
end
