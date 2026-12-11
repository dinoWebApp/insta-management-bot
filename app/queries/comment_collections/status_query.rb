# frozen_string_literal: true

module CommentCollections
  # 댓글 수집 상태 조회 — F4 화면용(PRD 8.3·9.5). 뷰에서 쿼리하지 않도록 결과 객체로 넘긴다.
  class StatusQuery
    Result = Struct.new(:status, :last_success_at, :next_run_at, :pause_reason, :pause_message,
                        :paused_until, :last_error_message, :post_count, :comment_count,
                        keyword_init: true)

    def initialize(connection:, interval_minutes: BotSetting.current.collection_interval_minutes,
                   target_post_days: BotSetting.current.target_post_days, now: Time.current)
      @connection = connection
      @interval_minutes = interval_minutes
      @target_post_days = target_post_days
      @now = now
    end

    def call
      state = CollectionState.first
      account_id = @connection&.instagram_account_id

      if @connection.nil?
        return Result.new(status: "idle", last_success_at: nil, next_run_at: nil, pause_reason: nil,
                          pause_message: nil, paused_until: nil, last_error_message: nil,
                          post_count: 0, comment_count: 0)
      end

      result = build_result(state, account_id)
      result.post_count = post_count(account_id)
      result.comment_count = comment_count(account_id)
      result
    end

    private

    def build_result(state, account_id)
      result = Result.new(last_success_at: state&.last_success_at, next_run_at: nil,
                          post_count: 0, comment_count: 0)

      if @connection.computed_status == "error"
        # 연결이 오류면 수집이 멈춘다(ACC-005)
        result.status = "stopped"
        result.pause_reason = "connection_error"
        result.pause_message = @connection.last_error_message
        return result
      end

      result.status = state&.status(connection: @connection, interval_minutes: @interval_minutes, at: @now) || "ok"

      if state&.paused?(at: @now)
        result.pause_reason = state.pause_reason
        result.pause_message = state.pause_message
        result.paused_until = state.paused_until
      end

      result.next_run_at = if result.paused_until.present?
        result.paused_until
      elsif state&.last_attempt_at.present?
        state.last_attempt_at + @interval_minutes.minutes
      end

      result
    end

    # 대상 기간 내 게시글 수(COL-003).
    def post_count(account_id)
      InstagramPost.for_account(account_id).posted_since(@now - @target_post_days.days).count
    end

    # 대상 기간 게시글에 달린 댓글 수.
    def comment_count(account_id)
      InstagramComment.joins(:instagram_post)
                      .where(instagram_posts: { instagram_account_id: account_id.to_s })
                      .where(instagram_posts: { posted_at: (@now - @target_post_days.days).. })
                      .count
    end
  end
end
