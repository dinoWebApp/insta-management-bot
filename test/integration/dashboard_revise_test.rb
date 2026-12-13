# frozen_string_literal: true

require "test_helper"

# 대시보드 승인 대기 함에서 답글 문구를 수정하는 흐름(RPL-011·PRD 10.2) —
# 루트 화면의 revise 폼 렌더 → POST revise → 문구 교체·이력 기록 → 대기 함 갱신까지 통합 검증.
class DashboardReviseTest < ActionDispatch::IntegrationTest
  include CollectionTestData

  NOW = Time.zone.local(2026, 12, 13, 10, 0, 0)

  def setup
    super # SEC-003 rate_limit 캐시 정리
    travel_to NOW
    @original_z_ai = Rails.application.credentials.config[:z_ai]
    Rails.application.credentials.config[:z_ai] = { api_key: "fake-zai-key-for-dashboard-revise-test" }
    Rails.application.credentials.instance_variable_set(:@options, nil)

    log_in_as
    create_connection!
    # 봇 켜기 3조건 충족 + 승인 모드 — 승인 대기 함이 렌더되려면 필요하다(RPL-014·DSH-004·9.2)
    BotSetting.current.update!(learning_state: "succeeded", learned_at: NOW, enabled: true, mode: "approval")

    post = create_post!
    @comment = create_comment!(post: post)
    @reply = InstagramReply.create!(instagram_comment: @comment, text: "원래 답글 문구", mode: "approval", status: "pending")
  end

  def teardown
    Rails.application.credentials.config[:z_ai] = @original_z_ai
    Rails.application.credentials.instance_variable_set(:@options, nil)
    travel_back
  end

  test "대시보드 승인 대기 함에서 답글 문구를 수정하면 이력이 남고 대기 함에 반영된다(RPL-011)" do
    get root_path

    assert_response :success
    assert_includes response.body, revise_comment_inbox_path(@comment) # 수정 폼 action
    assert_select "textarea[name='text']", text: "원래 답글 문구"       # 직전 문구가 채워진 textarea

    post revise_comment_inbox_path(@comment), params: { text: "대시보드에서 고친 문구" }

    assert_redirected_to comment_inbox_path
    assert_equal "답글 문구를 수정했습니다", flash[:notice]

    reloaded = @reply.reload
    assert_equal "대시보드에서 고친 문구", reloaded.text           # 문구 교체
    assert_equal 1, reloaded.text_history.size                     # 직전 문구가 이력으로(RPL-011)
    assert_equal "원래 답글 문구", reloaded.text_history.last["text"]
    assert_equal "pending", reloaded.status                        # pending 유지 — 수정은 기록일 뿐 발송이 아니다

    get root_path

    assert_response :success
    assert_includes response.body, "대시보드에서 고친 문구" # 승인 대기 함 목록에 새 문구 표시
  end
end
