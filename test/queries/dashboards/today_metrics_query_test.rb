# frozen_string_literal: true

require "test_helper"

module Dashboards
  # 오늘 지표 5종 쿼리 — F7 대시보드(PRD 9.2). '오늘'의 기준(DSH-001)과 지표별 범위를 검증한다.
  class TodayMetricsQueryTest < ActiveSupport::TestCase
    include CollectionTestData

    # 한국 시간 2026-12-12(토) 10:00 — config.time_zone = "Seoul"(DSH-001)
    TODAY = Time.zone.local(2026, 12, 12, 10, 0, 0)

    def setup
      travel_to TODAY
      @post = create_post!
    end

    def teardown
      travel_back
    end

    def query
      Dashboards::TodayMetricsQuery.new(now: TODAY).call
    end

    def create_reply!(comment, **overrides)
      InstagramReply.create!({
        instagram_comment: comment, text: "답글입니다", mode: "approval", status: "pending"
      }.merge(overrides))
    end

    test "새 댓글은 오늘 created_at 기준으로 센다 — 어제 23:59 제외·오늘 00:01 포함(DSH-001 경계)" do
      # 어제 23:59(KST) — '오늘' 경계 바로 밖
      create_comment!(post: @post, created_at: Time.zone.local(2026, 12, 11, 23, 59, 0))
      # 오늘 00:01(KST) — 경계 바로 안
      included = create_comment!(post: @post, created_at: Time.zone.local(2026, 12, 12, 0, 1, 0))

      assert_equal 1, query.new_comments
      assert_equal included.id, InstagramComment.where(created_at: TODAY.beginning_of_day..).sole.id
    end

    test "새 댓글은 대댓글도 포함해 센다(9.2 '달린 댓글' 기준)" do
      parent = create_comment!(post: @post)
      create_comment!(parent: parent, created_at: TODAY - 30.minutes)

      assert_equal 2, query.new_comments
    end

    test "발송 완료는 오늘 posted_at 기준 posted 답글만 센다" do
      comment = create_comment!(post: @post)
      create_reply!(comment, status: "posted", posted_at: TODAY - 2.hours) # 오늘 — 포함
      create_reply!(create_comment!(post: @post), status: "posted",
                    posted_at: Time.zone.local(2026, 12, 11, 20, 0, 0)) # 어제 — 제외
      create_reply!(create_comment!(post: @post), status: "pending") # 미발송 — 제외

      assert_equal 1, query.posted_today
    end

    test "승인 대기·보류는 현재 상태 건수다 — 과거 생성 여부와 무관" do
      today_comment = create_comment!(post: @post)
      yesterday_comment = create_comment!(post: @post,
                                          created_at: Time.zone.local(2026, 12, 11, 15, 0, 0))
      create_reply!(today_comment, status: "pending")
      create_reply!(yesterday_comment, status: "hold", hold_reason: "가드") # 어제 만든 보류도 현재 건수에 포함

      result = query
      assert_equal 1, result.pending_now
      assert_equal 1, result.hold_now
    end

    test "승인 대기는 운영자가 직접 대댓글을 단 댓글의 답글을 제외한다(9.2 — 승인 대기 함과 동일 기준)" do
      owner_replied = create_comment!(post: @post)
      create_owner_reply!(parent: owner_replied) # 운영자가 직접 답한 대댓글
      create_reply!(owner_replied, status: "pending") # 제외 대상

      normal = create_comment!(post: @post)
      create_reply!(normal, status: "pending") # 카운트 대상

      assert_equal 1, query.pending_now
    end

    test "실패는 오늘 실패 처리(updated_at)된 답글만 센다" do
      # 실패 마감 시각 열이 없어 updated_at으로 대체한다(쿼리 주석 — 11.3)
      comment = create_comment!(post: @post)
      create_reply!(comment, status: "failed", failure_kind: "temporary", updated_at: TODAY - 1.hour)
      create_reply!(create_comment!(post: @post), status: "failed", failure_kind: "temporary",
                    updated_at: Time.zone.local(2026, 12, 11, 18, 0, 0)) # 어제 실패 — 제외

      assert_equal 1, query.failed_today
    end

    test "실패 행이어도 같은 댓글에 이후 posted 답글이 있으면 failed_today에서 제외한다(9.2 조치 대기)" do
      comment = create_comment!(post: @post)
      failed = create_reply!(comment, status: "failed", failure_kind: "temporary",
                             updated_at: TODAY - 2.hours)
      create_reply!(comment, status: "posted", posted_at: TODAY - 1.hour) # 재시도로 해결 — 이력

      assert_equal 0, query.failed_today
      assert InstagramReply.exists?(failed.id) # 이력 행은 삭제되지 않는다(RPL-011)
    end

    test "실패 행에 이후 답글이 없으면 failed_today에 포함한다(9.2 경계)" do
      comment = create_comment!(post: @post)
      create_reply!(comment, status: "failed", failure_kind: "temporary",
                    updated_at: TODAY - 1.hour)

      assert_equal 1, query.failed_today
    end

    test "hold 행이어도 같은 댓글에 이후 pending 답글이 있으면 hold_now에서 제외한다(9.2 조치 대기)" do
      comment = create_comment!(post: @post)
      create_reply!(comment, status: "hold", hold_reason: "가드")
      create_reply!(comment, status: "pending") # 다시 생성으로 교체 — 이전 hold는 해결된 이력

      assert_equal 0, query.hold_now
    end

    test "hold 행에 이후 답글이 없으면 hold_now에 포함한다(9.2 경계)" do
      comment = create_comment!(post: @post)
      create_reply!(comment, status: "hold", hold_reason: "가드")

      assert_equal 1, query.hold_now
    end

    test "이후 답글이 posted·pending이 아니면(failed·hold) 제외하지 않는다(9.2 경계)" do
      comment = create_comment!(post: @post)
      create_reply!(comment, status: "hold", hold_reason: "가드")
      create_reply!(comment, status: "failed", failure_kind: "temporary") # 해결 아님 — 재실패

      assert_equal 1, query.hold_now
    end

    test "데이터가 없으면 지표 5종이 모두 0이다" do
      result = query
      assert_equal [ 0, 0, 0, 0, 0 ],
                   result.to_a
    end
  end
end
