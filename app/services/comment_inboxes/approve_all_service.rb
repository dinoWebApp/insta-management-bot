# frozen_string_literal: true

module CommentInboxes
  # 댓글함 일괄 승인 발송(RPL-001 — 2026-12-16 운영 실측) — 현재 필터 조건의 승인 대기
  # pending 답글 전부를 승인한다. 대시보드의 dashboards#approve_all(전체 pending)과 별개로
  # 댓글함의 현재 필터 목록만 대상으로 한다.
  # 상태는 강제로 pending_approval로 고정한다(버튼이 승인 대기 탭에서만 노출돼도 이중 검증 — RPL-001).
  # 대상 댓글 범위는 InboxQuery의 공개 진입점(comments_for_status)으로 얻는다 — 필터 로직
  # (기간·검색·게시글·계정주인 직접 답변 제외)의 단일 정의를 재구현하지 않는다.
  # 승인은 ReplyDeliveries::ApproveReplyService가 자체 검증(pending·approval 모드)하므로 방어선이 이중이다.
  # Service는 params·request·Current를 받지 않는다(컨트롤러가 filter_params를 해시로 넘긴다).
  class ApproveAllService
    Result = Struct.new(:approved_count, keyword_init: true)

    def initialize(filters: {}, now: Time.current)
      @filters = filters.to_h.symbolize_keys.except(:status, :page) # 상태·페이지는 서비스가 결정한다
      @now = now
    end

    def call
      approved_count = 0
      pending_replies.find_each do |reply|
        approved_count += 1 if ReplyDeliveries::ApproveReplyService.new(reply: reply, now: @now).call.ok?
      end
      Result.new(approved_count: approved_count)
    end

    private

    attr_reader :filters, :now

    # 승인 대상 답글 — 필터 조건의 승인 대기 탭 댓글 범위 × pending × 미승인(이미 승인된
    # 발송 대기 행의 재승인 방지). dashboards#approve_all과 같은 find_each 승인 패턴.
    def pending_replies
      comment_ids = InboxQuery.new(filters: filters, now: @now)
                              .comments_for_status("pending_approval").select(:id)
      InstagramReply.where(status: "pending", approved_at: nil, instagram_comment_id: comment_ids)
                    .order(:id)
    end
  end
end
