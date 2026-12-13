# frozen_string_literal: true

module Dashboards
  # 오늘 지표 5종 조회 — F7 대시보드용(PRD 9.2). 뷰에서 쿼리하지 않도록 결과 객체로 넘긴다.
  # '오늘'은 한국 시간 기준 0시부터 24시까지다(DSH-001 — config.time_zone = "Seoul").
  class TodayMetricsQuery
    Result = Struct.new(:new_comments, :posted_today, :pending_now, :hold_now, :failed_today,
                        keyword_init: true)

    # 조치 대기 제외 조건(9.2 — 2026-12-13 운영 피드백) — 같은 댓글에 이후 새 답글(발송 완료·
    # 승인 대기)이 있으면 해결된 이력으로 본다(다시 생성·재시도로 교체된 이전 실패·보류 행 제외).
    # 파라미터 없는 문자열 상수 — 인젝션 무관.
    SUPERSEDED_BY_NEWER_REPLY = <<~SQL.squish
      EXISTS (
        SELECT 1 FROM instagram_replies newer
        WHERE newer.instagram_comment_id = instagram_replies.instagram_comment_id
          AND newer.id > instagram_replies.id
          AND newer.status IN ('posted', 'pending')
      )
    SQL

    def initialize(now: Time.current)
      @today = now.beginning_of_day..
    end

    def call
      Result.new(
        new_comments: new_comments,
        posted_today: posted_today,
        pending_now: pending_now,
        hold_now: hold_now,
        failed_today: failed_today
      )
    end

    private

    # 새 댓글 — 오늘 수집된 댓글 전체(대댓글 포함, '달린 댓글' 기준). 수집 시각은 created_at.
    def new_comments
      InstagramComment.where(created_at: @today).count
    end

    # 발송 완료 — 오늘 인스타그램에 게시된 답글(posted_at 기준).
    def posted_today
      InstagramReply.where(status: "posted", posted_at: @today).count
    end

    # 승인 대기 — 현재 pending 상태이면서 운영자가 직접 대댓글을 단 댓글의 답글은 제외한다
    # (승인 대기 함 bot_pending_replies와 동일 기준 — 카드와 함의 수치 정합, 9.2·RPL-001).
    def pending_now
      InstagramReply.where(status: "pending")
                    .joins(:instagram_comment)
                    .where.not(instagram_comments: { id: InstagramComment.by_kind("owner")
                                                                        .where.not(parent_id: nil).select(:parent_id) })
                    .count
    end

    # 보류 — 현재 hold 상태이면서 같은 댓글에 이후 새 답글이 없는 행(조치 대기 기준, 9.2).
    def hold_now
      InstagramReply.where(status: "hold").where.not(SUPERSEDED_BY_NEWER_REPLY).count
    end

    # 실패 — 오늘 실패로 처리된 답글 수. 실패 '마감 시각' 열이 없어 updated_at(상태 전이 시각)으로 대체한다.
    # 이후 새 답글(재생성·재시도)로 해결된 이력 행은 제외한다(조치 대기 기준, 9.2).
    def failed_today
      InstagramReply.where(status: "failed", updated_at: @today)
                    .where.not(SUPERSEDED_BY_NEWER_REPLY).count
    end
  end
end
