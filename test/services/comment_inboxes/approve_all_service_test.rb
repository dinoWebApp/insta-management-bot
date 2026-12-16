# frozen_string_literal: true

require "test_helper"

module CommentInboxes
  # 댓글함 일괄 승인 서비스 테스트 — RPL-001(현재 필터 조건 목록만 승인·2026-12-16 운영 실측).
  # 승인은 ReplyDeliveries::ApproveReplyService 위임이라 외부 API 호출이 없다(발송은 별도 잡).
  class ApproveAllServiceTest < ActiveSupport::TestCase
    setup do
      @post = CollectionTestData.create_post!
      @other_post = CollectionTestData.create_post!
      @now = Time.current
    end

    def make_comment(post: @post, **overrides)
      CollectionTestData.create_comment!(post: post, commented_at: 30.minutes.ago, **overrides)
    end

    def make_pending_reply(comment, mode: "approval", **overrides)
      InstagramReply.create!({
        instagram_comment_id: comment.id, status: "pending", text: "답글 문구", mode: mode
      }.merge(overrides))
    end

    def service(filters: {})
      CommentInboxes::ApproveAllService.new(filters: filters, now: @now)
    end

    test "현재 필터 조건의 승인 대기 pending 답글을 모두 승인하고 건수를 돌려준다(RPL-001)" do
      c1 = make_comment
      c2 = make_comment
      r1 = make_pending_reply(c1)
      r2 = make_pending_reply(c2)

      result = service.call

      assert_equal 2, result.approved_count
      assert_not_nil r1.reload.approved_at
      assert_not_nil r2.reload.approved_at
    end

    test "필터 조건(게시글) 밖의 pending 답글은 승인하지 않는다(RPL-001)" do
      target = make_pending_reply(make_comment(post: @post))
      outside = make_pending_reply(make_comment(post: @other_post))

      result = service(filters: { instagram_post_id: @post.id }).call

      assert_equal 1, result.approved_count
      assert_not_nil target.reload.approved_at
      assert_nil outside.reload.approved_at
    end

    test "운영자가 직접 대댓글을 단 댓글의 pending 답글은 승인 대상에서 제외한다(8.5·RPL-001)" do
      # InboxQuery pending_approval 조건 — 계정주인 직접 답변 댓글은 승인 대기 탭에서 제외
      answered = make_comment
      CollectionTestData.create_owner_reply!(parent: answered)
      reply = make_pending_reply(answered)
      normal = make_pending_reply(make_comment)

      result = service.call

      assert_equal 1, result.approved_count
      assert_nil reply.reload.approved_at
      assert_not_nil normal.reload.approved_at
    end

    test "이미 approved_at이 있는 발송 대기 행은 재승인하지 않는다(2026-12-16 운영 실측)" do
      comment = make_comment
      approved_at = 1.hour.ago.change(usec: 0)
      reply = make_pending_reply(comment, approved_at: approved_at)

      result = service.call

      assert_equal 0, result.approved_count
      assert_equal approved_at, reply.reload.approved_at # 기존 승인 시각 유지
    end

    test "status 필터를 줘도 승인 대기(pending_approval)로 강제한다 — 이중 검증(RPL-001)" do
      # 버튼이 승인 대기 탭에서만 노출돼도 서비스가 상태를 강제한다
      pending_reply = make_pending_reply(make_comment)

      result = service(filters: { status: "posted" }).call

      assert_equal 1, result.approved_count
      assert_not_nil pending_reply.reload.approved_at
    end

    test "auto 모드 pending 답글은 승인하지 않는다(RPL-003 — 모드 전환 소급 없음)" do
      # pending_approval 탭은 status만 보므로 auto 모드 행이 탭 건수에 포함될 수 있다.
      # ApproveReplyService가 mode != approval을 거절하므로 안전 방향 — 동작을 고정한다
      auto_reply = make_pending_reply(make_comment, mode: "auto")
      approval_reply = make_pending_reply(make_comment)

      result = service.call

      assert_equal 1, result.approved_count
      assert_nil auto_reply.reload.approved_at
      assert_not_nil approval_reply.reload.approved_at
    end

    test "대상이 없으면 승인 0건의 Result를 돌려준다(RPL-001)" do
      result = service.call

      assert_equal 0, result.approved_count
    end

    test "검색 필터(q)도 적용한다 — 필터 로직은 InboxQuery 단일 정의를 따른다(RPL-001)" do
      matched = make_pending_reply(make_comment(text: "예약 문의드립니다"))
      unmatched = make_pending_reply(make_comment(text: "완전 맛있어요"))

      result = service(filters: { q: "예약" }).call

      assert_equal 1, result.approved_count
      assert_not_nil matched.reload.approved_at
      assert_nil unmatched.reload.approved_at
    end
  end
end
