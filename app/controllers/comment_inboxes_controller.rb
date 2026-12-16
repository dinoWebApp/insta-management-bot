# frozen_string_literal: true

# 댓글함(F8·9.3) — 목록·필터와 상태별 행 작업. 행 작업은 3단계 서비스 진입점을 호출만 하고
# 결과(성공·실패 사유)를 플래시로 표시한다(RPL-001~003·011~013). POST만 허용하는 행 작업은
# 3-S가 `resource :comment_inbox`의 member 라우트로 연결한다.
class CommentInboxesController < ApplicationController
  # 8.5 표시 상태 — 화면 라벨(13.2). 상태는 색과 텍스트로 함께 표시한다(12.5).
  DISPLAY_STATUS_LABELS = {
    unprocessed: "미처리",
    pending: "승인 대기",
    posting: "발송 중",
    posted: "발송 완료",
    failed: "실패",
    hold: "보류",
    rejected: "거절됨",
    deleted: "삭제됨",
    owner_answered: "계정주인이 답변",
    skipped: "건너뜀"
  }.freeze

  helper_method :display_status_label

  def index
    session[:comment_inbox_filters] = filter_params.to_unsafe_h
    @filter_params = filter_params
    @posts = InstagramPost.order(posted_at: :desc).limit(100)
    @result = CommentInboxes::InboxQuery.new(filters: filter_params, now: Time.current).call
    @send_waiting_count = InstagramReply.send_waiting.count # 발송 대기(9.3) — 시간당 상한 대기 안내용
  end

  # 승인하고 발송(RPL-001) — pending + approval 행만 승인되고 발송 잡이 이어받는다.
  def approve
    with_pending_reply do |reply|
      result = ReplyDeliveries::ApproveReplyService.new(reply: reply).call
      flash_after(result, success_message: "승인했습니다 — 발송이 곧 진행됩니다")
    end
  end

  # 일괄 승인 발송(RPL-001) — 현재 필터 조건의 승인 대기 목록만 승인하고 발송 잡을 한 번 부른다.
  # 상태는 서비스가 pending_approval로 강제한다(이중 검증). 대시보드 전체 승인은 dashboards#approve_all.
  def approve_all
    result = CommentInboxes::ApproveAllService.new(filters: filter_params).call
    SendRepliesJob.perform_later if result.approved_count.positive?

    if result.approved_count.positive?
      redirect_with_notice("승인 대기 #{result.approved_count}건을 승인했습니다 — 발송이 곧 진행됩니다")
    else
      redirect_with_alert("승인할 답글이 없습니다")
    end
  end

  # 문구 수정(RPL-011) — 발송 전 상태(pending·hold·failed·rejected·deleted)의 문구를 운영자가 고친다.
  # 위반 문구(URL·길이 초과)·수정 불가 상태는 서비스가 error로 돌려준다(GEN-006·007).
  def revise
    with_editable_reply do |reply|
      result = ReplyDeliveries::ReviseReplyService.new(reply: reply, text: params[:text].to_s).call
      flash_after(result, success_message: "답글 문구를 수정했습니다")
    end
  end

  # 거절(RPL-011) — 사유 4종은 RejectReplyService::REJECT_REASONS가 관리한다.
  def reject
    with_pending_reply do |reply|
      result = ReplyDeliveries::RejectReplyService.new(reply: reply, reason: params[:reason].to_s).call
      flash_after(result, success_message: "답글을 거절했습니다")
    end
  end

  # 직접 작성(RPL-012) — 운영자 문구로 답글 행을 만들어 곧바로 발송 흐름에 넣는다.
  def manual
    comment = InstagramComment.find(params[:id])
    result = ReplyDeliveries::CreateManualReplyService.new(comment: comment, text: params[:text].to_s).call
    flash_after(result, success_message: "직접 작성한 답글을 발송 대기열에 넣었습니다")
  rescue ActiveRecord::RecordNotFound
    redirect_with_alert("댓글을 찾을 수 없습니다")
  end

  # 다시 생성 백그라운드 잡(PRD 9.3) — reasoning high 생성이 100초를 넘기면 Cloudflare 504가
  # 나므로(2026-12-13 운영 장애) 큐에서 실행하고 즉시 안내로 응답한다. 재생성 불가 상태는
  # 즉시 거절하고, 활성 충돌(GEN-011) 등 상세 판정은 잡의 RegenerateReplyService가 재검증한다.
  def regenerate
    reply = InstagramReply.where(instagram_comment_id: params[:id]).order(:id).last
    return redirect_with_alert("다시 생성할 답글이 없습니다") unless reply

    unless ReplyGenerations::RegenerateReplyService::REGENERABLE_STATUSES.include?(reply.status)
      return redirect_with_alert("발송 중이거나 발송된 답글은 다시 생성할 수 없습니다")
    end

    ::RegenerateReplyJob.perform_later(reply.id)
    redirect_with_notice("다시 생성을 진행 중입니다 — 1분 내외 걸릴 수 있어요. 잠시 후 새로고침하면 새 답글이 표시됩니다")
  end

  # 발송 완료 답글 삭제(RPL-013) — 확인 단계(turbo_confirm)를 거친다.
  def delete_posted
    reply = InstagramReply.where(instagram_comment_id: params[:id], status: "posted").order(:id).last
    return redirect_with_alert("발송 완료된 답글이 없습니다") unless reply

    result = ReplyDeliveries::DeletePostedReplyService.new(reply: reply).call
    flash_after(result, success_message: "인스타그램에서 답글을 삭제했습니다")
  end

  # 발송 재시도(RPL-009) — 잡을 큐에 넣기만 한다. 재시도 상한·간격은 잡이 관리한다.
  def retry_send
    SendRepliesJob.perform_later
    redirect_with_notice("발송 재시도를 큐에 넣었습니다")
  end

  private

  def filter_params
    params.permit(:status, :period, :from, :to, :instagram_post_id, :q, :page)
  end

  # 행 작업은 댓글(id)을 받아 현재 처리 대상 답글을 찾는다.
  def with_pending_reply
    reply = InstagramReply.where(instagram_comment_id: params[:id], status: "pending").order(:id).last
    return redirect_with_alert("승인 대기 답글이 없습니다") unless reply

    yield reply
  rescue ActiveRecord::RecordNotFound
    redirect_with_alert("댓글을 찾을 수 없습니다")
  end

  # 문구 수정용 — 발송 전 상태(pending·hold·failed·rejected·deleted)의 최신 행을 찾는다.
  def with_editable_reply
    reply = InstagramReply.where(instagram_comment_id: params[:id], status: ReplyDeliveries::ReviseReplyService::EDITABLE_STATUSES)
                          .order(:id).last
    return redirect_with_alert("수정할 답글이 없습니다") unless reply

    yield reply
  rescue ActiveRecord::RecordNotFound
    redirect_with_alert("댓글을 찾을 수 없습니다")
  end

  def flash_after(result, success_message:)
    if result.ok?
      redirect_with_notice(success_message)
    else
      redirect_with_alert(result.message.presence || "처리하지 못했습니다")
    end
  end

  def redirect_with_notice(message)
    redirect_to comment_inbox_path(session[:comment_inbox_filters] || {}), notice: message, status: :see_other
  end

  def redirect_with_alert(message)
    redirect_to comment_inbox_path(session[:comment_inbox_filters] || {}), alert: message, status: :see_other
  end

  def display_status_label(status)
    DISPLAY_STATUS_LABELS.fetch(status.to_sym, status.to_s)
  end
end
