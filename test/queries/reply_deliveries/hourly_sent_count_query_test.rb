# frozen_string_literal: true

require "test_helper"

# 직전 1시간 발송 수(RPL-006 시간당 상한 판정용).
class ReplyDeliveries::HourlySentCountQueryTest < ActiveSupport::TestCase
  setup do
    @post = CollectionTestData.create_post!
    @now = Time.current
  end

  def create_reply_row!(status:, posted_at: nil)
    InstagramReply.create!(
      instagram_comment: CollectionTestData.create_comment!(post: @post),
      text: "답변", mode: "auto", status: status,
      posted_at: posted_at
    )
  end

  test "직전 1시간 안의 posted만 센다" do
    # RPL-006 — 정상
    create_reply_row!(status: "posted", posted_at: @now - 10.minutes)
    create_reply_row!(status: "posted", posted_at: @now - 59.minutes)

    assert_equal 2, ReplyDeliveries::HourlySentCountQuery.new(now: @now).call
  end

  test "1시간이 지난 posted는 세지 않는다" do
    # RPL-006 경계 — 조회 구간 밖
    create_reply_row!(status: "posted", posted_at: @now - 1.hour - 1.second)
    create_reply_row!(status: "posted", posted_at: @now - 2.hours)

    assert_equal 0, ReplyDeliveries::HourlySentCountQuery.new(now: @now).call
  end

  test "경계 시각(1시간 전)은 구간에 포함된다" do
    # RPL-006 경계 — (now - 1.hour).. 포함 범위
    create_reply_row!(status: "posted", posted_at: @now - 1.hour)

    assert_equal 1, ReplyDeliveries::HourlySentCountQuery.new(now: @now).call
  end

  test "posted가 아닌 상태는 세지 않는다" do
    # RPL-006 — 성공 발송만 상한에 센다
    create_reply_row!(status: "pending")
    create_reply_row!(status: "posting")
    create_reply_row!(status: "failed")

    assert_equal 0, ReplyDeliveries::HourlySentCountQuery.new(now: @now).call
  end
end
