# frozen_string_literal: true

require "test_helper"

# CSRF 보호 — 운영과 동일 조건(allow_forgery_protection = true)에서 검증한다(SEC-001 인접·12.3).
# test 환경은 기본 false라 테스트 안에서만 true로 뒤집고 teardown에서 원복한다.
# 토큰 없는 요청은 ActionController::InvalidAuthenticityToken(예외 응답 매핑상 422)으로 막힌다.
class CsrfProtectionTest < ActionDispatch::IntegrationTest
  setup do
    @original_allow_forgery_protection = ActionController::Base.allow_forgery_protection
    @original_show_exceptions = Rails.application.env_config["action_dispatch.show_exceptions"]
    ActionController::Base.allow_forgery_protection = true
    Rails.application.env_config["action_dispatch.show_exceptions"] = "true"
    Rails.cache.clear # SEC-003 시도 제한 집계 초기화
  end

  teardown do
    ActionController::Base.allow_forgery_protection = @original_allow_forgery_protection
    Rails.application.env_config["action_dispatch.show_exceptions"] = @original_show_exceptions
    Rails.cache.clear
  end

  # CSRF가 켜진 환경용 로그인 — 로그인 폼을 렌더해 토큰을 발급받은 뒤 제출한다.
  # 로그인 성공 시 세션이 재발급되어 토큰도 새로 발급되므로, 로그인 뒤의 POST는 그때마다
  # 폼을 렌더해 세션 토큰을 다시 읽어야 한다.
  def log_in_with_csrf
    get login_path
    assert_response :success
    post session_path, params: {
      session: { login_id: operators(:admin).login_id, password: TEST_PASSWORD },
      authenticity_token: session[:_csrf_token]
    }
    assert_redirected_to root_path # 대시보드로 — 로그인 성공
  end

  def create_pending_reply!
    setting = BotSetting.current
    setting.update!(mode: "approval")
    post_data = CollectionTestData.create_post!
    comment = CollectionTestData.create_comment!(post: post_data)
    InstagramReply.create!(instagram_comment: comment, text: "답변드려요", mode: "approval")
  end

  test "토큰 없는 POST는 422로 막힌다 — 세션 생성·답글 작업 (SEC-001)" do
    # 세션 생성 — 로그인 시도조차 처리되지 않는다
    post session_path, params: { session: { login_id: operators(:admin).login_id, password: TEST_PASSWORD } }
    assert_response :unprocessable_entity
    assert_equal 422, response.status

    # 답글 작업(승인) — 로그인해 있어도 토큰이 없으면 컨트롤러에 도달하지 않는다
    log_in_with_csrf
    reply = create_pending_reply!

    post approve_comment_inbox_path(reply.instagram_comment_id)
    assert_response :unprocessable_entity
    assert_equal "pending", reply.reload.status # 승인 기록 없음 — 작업이 실행되지 않았다
  end

  test "올바른 토큰 POST는 성공한다 — 세션 생성·답글 승인 (SEC-001)" do
    log_in_with_csrf
    reply = create_pending_reply!

    get comment_inbox_path # 폼 렌더로 세션 토큰 확보
    assert_response :success
    post approve_comment_inbox_path(reply.instagram_comment_id),
         params: { authenticity_token: session[:_csrf_token] }
    assert_redirected_to comment_inbox_path
    assert_not_nil reply.reload.approved_at # 승인 기록 — 발송 잡이 posting으로 넘긴다(RPL-001)
  end

  test "설정 화면 PATCH — 토큰 없으면 422, 있으면 303 (SEC-001)" do
    log_in_with_csrf

    patch bot_settings_path, params: { bot_setting: { mode: "approval" } }
    assert_response :unprocessable_entity

    get bot_settings_path # 폼 렌더로 세션 토큰 확보
    assert_response :success
    patch bot_settings_path, params: {
      bot_setting: { mode: "approval", collection_interval_minutes: 5, target_post_days: 30,
                     reply_validity_hours: 24, hourly_send_limit: 20, reply_max_length: 500,
                     tone_guide: "", ai_model: "glm-5.4" },
      authenticity_token: session[:_csrf_token]
    }
    assert_redirected_to bot_settings_path
    assert_equal 303, response.status
    assert_equal "approval", BotSetting.current.mode
  end
end
