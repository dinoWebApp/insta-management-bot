# frozen_string_literal: true

require "test_helper"

module ReplyGenerations
  # 대상 판정 쿼리 — F5(PRD 7장 F5 구현 방식). 쿼리는 'skip 기록 없음 + 활성 답글 없음'만 좁히고
  # 판정(운영자·방문자·봇 꺼짐·숨김·유효 시간·차단·이미 답한)은 서비스 몫이다.
  class PendingTargetsQueryTest < ActiveSupport::TestCase
    def setup
      @post = CollectionTestData.create_post!
    end

    def query
      ReplyGenerations::PendingTargetsQuery.new
    end

    test "skip 기록이 없는 최상위 방문자 댓글만 대상으로 반환한다" do
      # GEN-003 — 평가 대상은 넓게, 좁히는 조건은 skip 기록·활성 답글뿐
      target = CollectionTestData.create_comment!(post: @post)
      skipped = CollectionTestData.create_comment!(post: @post, text: "이미 평가됨")
      skipped.record_generation_skip!(ReplyGenerations::SKIP_REASONS[:validity_expired])

      assert_equal [ target.id ], query.call.map(&:id)
    end

    test "활성 답글이 있는 댓글은 대상에서 뺀다" do
      # GEN-011 — 댓글 1개에 활성 답글 1개. pending 행이 있으면 재평가하지 않는다
      comment = CollectionTestData.create_comment!(post: @post)
      InstagramReply.create!(instagram_comment: comment, text: "답글", mode: "approval", status: "pending")
      other = CollectionTestData.create_comment!(post: @post)

      assert_equal [ other.id ], query.call.map(&:id)
    end

    test "활성이 아닌 답글 이력(hold·failed·rejected·deleted)은 대상에서 빼지 않는다" do
      # F5 구현 방식 — 판정은 서비스가 하고 이력 행 있음도 쿼리에서 좁히지 않는다
      %w[hold failed rejected deleted].each do |status|
        post = CollectionTestData.create_post!
        comment = CollectionTestData.create_comment!(post: post)
        InstagramReply.create!(instagram_comment: comment, text: "이력", mode: "approval", status: status)
        assert_includes query.call.map(&:id), comment.id, "상태 #{status} 이력도 넓은 대상에 포함돼야 한다"
      end
    end

    test "최신순(commented_at 내림)으로 반환한다" do
      old = CollectionTestData.create_comment!(post: @post, commented_at: 5.hours.ago)
      fresh = CollectionTestData.create_comment!(post: @post, commented_at: 1.hour.ago)

      assert_equal [ fresh.id, old.id ], query.call.map(&:id)
    end

    test "skip 기록이 있으면 다시 평가 대상이 되지 않는다(한 댓글 1회 평가)" do
      # GEN-003 — 한 댓글은 첫 사유에서 마치고 재평가하지 않는다
      comment = CollectionTestData.create_comment!(post: @post)
      comment.record_generation_skip!(ReplyGenerations::SKIP_REASONS[:owner_comment])

      assert_empty query.call
    end
  end
end
