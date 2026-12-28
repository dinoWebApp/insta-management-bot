# 대시보드 — 로그인 직후 첫 화면(PRD 7장 F7·9.2). 로그인 필요는 ApplicationController 기본값(SEC-001).
class DashboardsController < ApplicationController
  def show
    @connection = InstagramConnection.current

    @metrics = Dashboards::TodayMetricsQuery.new.call
    @warnings = Dashboards::WarningsQuery.new.call
    @bot_setting = BotSetting.current
    @collection_status = CommentCollections::StatusQuery.new(connection: @connection).call
    @tone_summary = ToneLearnings::SummaryQuery.new(connection: @connection).call

    @today_comments = today_comments
    @bot_replies_by_comment = bot_replies_by_comment(@today_comments)
    @today_replies = today_replies
    @onboarding_step = onboarding_step(@connection)

    @pending_count = bot_pending_replies.count
    @pending_replies = bot_pending_replies
                       .includes(instagram_comment: :instagram_post)
                       .order(created_at: :desc, id: :desc).limit(5).to_a

    # 답방 대기 수(9.6) — 0명이면 카드를 표시하지 않는다(DSH-003 조치 필요 항목만).
    @reciprocal_pending_count = ReciprocalVisits::AccountsQuery.new.call.pending_count
  end

  # 승인하고 발송(9.2 승인 대기 함) — pending 답글 전부를 승인하고 발송 잡을 한 번만 부른다(RPL-001).
  def approve_all
    approved = bot_pending_replies.find_each.count do |reply|
      ReplyDeliveries::ApproveReplyService.new(reply: reply).call.ok?
    end
    SendRepliesJob.perform_later if approved.positive?

    if approved.positive?
      redirect_to root_path, notice: "승인 대기 #{approved}건을 승인했습니다 — 발송이 곧 진행됩니다.", status: :see_other
    else
      redirect_to root_path, alert: "승인할 답글이 없습니다.", status: :see_other
    end
  end

  private

  # 승인 대기(pending) 봇 답글 — 운영자가 직접 대댓글을 단 댓글은 제외한다(RPL-001·004 정합화:
  # 운영자가 이미 직접 답했으면 봇 pending 답글은 승인 함·전체 승인 대상이 아니다. 발송 안전은 RPL-004 직전 확인 유지).
  def bot_pending_replies
    InstagramReply.where(status: "pending")
                  .joins(:instagram_comment)
                  .where.not(instagram_comments: { id: InstagramComment.by_kind("owner")
                                                                      .where.not(parent_id: nil).select(:parent_id) })
  end

  # 오늘 달린 댓글 최신 10건 — 최상위 방문자 댓글(9.2).
  def today_comments
    InstagramComment.top_level.visible
                    .where(created_at: Time.zone.now.beginning_of_day..)
                    .includes(:instagram_post)
                    .newest_first.limit(10).to_a
  end

  # 댓글별 봇 답글 이력(GEN-011 활성 1행 + 이력) — InstagramComment#replies는 대댓글이라 별도로 읽는다.
  def bot_replies_by_comment(comments)
    return {} if comments.empty?

    InstagramReply.where(instagram_comment_id: comments.map(&:id))
                  .order(created_at: :asc, id: :asc)
                  .group_by(&:instagram_comment_id)
  end

  # 오늘 생성된 답글 최신 10건 — 봇·운영자 전부(11.3 생성 1회 = 1행).
  def today_replies
    InstagramReply.where(created_at: Time.zone.now.beginning_of_day..)
                  .includes(instagram_comment: :instagram_post)
                  .order(created_at: :desc, id: :desc).limit(10).to_a
  end

  # 처음 사용 안내 — 다음 할 일 1단계만 안내한다(DSH-004). 모두 충족하면 nil.
  def onboarding_step(connection)
    return 1 if connection.nil?
    return 2 if %w[never interrupted failed].include?(@tone_summary.state)
    return 3 unless @bot_setting.bot_on?

    nil
  end
end
