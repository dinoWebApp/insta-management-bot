# frozen_string_literal: true

module Dashboards
  # 오늘 지표 5종 조회 — F7 대시보드용(PRD 9.2). 뷰에서 쿼리하지 않도록 결과 객체로 넘긴다.
  # '오늘'은 한국 시간 기준 0시부터 24시까지다(DSH-001 — config.time_zone = "Seoul").
  class TodayMetricsQuery
    Result = Struct.new(:new_comments, :posted_today, :pending_now, :hold_now, :failed_today,
                        keyword_init: true)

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

    # 승인 대기 — 현재 pending 상태인 답글 수(현재 건수).
    def pending_now
      InstagramReply.where(status: "pending").count
    end

    # 보류 — 현재 hold 상태인 답글 수(현재 건수).
    def hold_now
      InstagramReply.where(status: "hold").count
    end

    # 실패 — 오늘 실패로 처리된 답글 수. 실패 '마감 시각' 열이 없어 updated_at(상태 전이 시각)으로 대체한다.
    def failed_today
      InstagramReply.where(status: "failed", updated_at: @today).count
    end
  end
end
