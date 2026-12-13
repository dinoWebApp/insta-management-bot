# frozen_string_literal: true

require "test_helper"

# 다시 생성 백그라운드 잡 테스트(PRD 9.3) — reasoning high 생성을 동기 요청에서 큐로 옮긴
# 2026-12-13 운영 장애 대응. 컨트롤러는 큐잉만 하고 실제 생성은 이 잡이 RegenerateReplyService로
# 수행한다(RPL-011·GEN-010·GEN-011 판정은 서비스가 재검증).
class RegenerateReplyJobTest < ActiveJob::TestCase
  include CollectionTestData

  def setup
    @post = CollectionTestData.create_post!
    @setting = BotSetting.current
    @setting.update!(tone_guide: "친절하고 짧게 답한다")
  end

  # 잡은 클라이언트를 주입받지 못하므로 WebMock으로 Z.ai 응답을 스텁한다(외부 API 실호출 금지).
  def with_fake_z_ai_client
    stub_z_ai(json: { "choices" => [ { "message" => { "content" => JSON.generate({ "reply" => "다시 만든 답글" }) },
                                      "finish_reason" => "stop" } ],
                      "usage" => { "prompt_tokens" => 12, "completion_tokens" => 8 } })
    yield
  end

  test "perform이 RegenerateReplyService를 호출해 같은 댓글에 새 pending 답글을 만든다(RPL-011)" do
    comment = CollectionTestData.create_comment!(post: @post, commented_at: Time.current - 1.minute,
                                                collected_with_bot_on: true)
    old_reply = InstagramReply.create!(instagram_comment: comment, text: "기존 문구",
                                       mode: @setting.mode, status: "hold")

    with_fake_z_ai_client do
      RegenerateReplyJob.perform_now(old_reply.id)
    end

    replies = InstagramReply.where(instagram_comment_id: comment.id).order(:id)
    assert_equal 2, replies.size                # 이전 행은 이력으로 남는다(RPL-011)
    assert_equal "hold", replies.first.status
    new_reply = replies.last
    assert_equal "pending", new_reply.status
    assert_equal "다시 만든 답글", new_reply.text
  end

  test "reply_id가 존재하지 않으면 아무 일 없이 통과한다" do
    assert_nothing_raised do
      RegenerateReplyJob.perform_now(999_999)
    end
    assert_equal 0, InstagramReply.count
  end
end
