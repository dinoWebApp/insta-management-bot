# frozen_string_literal: true

require "test_helper"

module ReciprocalVisits
  # 답방 도우미 계정 목록 쿼리(9.6) — 대기/완료 판정·자동 재대기·30일 경계·정렬을 검증한다.
  # 시계를 고정한다(travel_to — 나노초 잘림으로 경계 판정이 뒤집히는 실측 교훈).
  class AccountsQueryTest < ActiveSupport::TestCase
    include CollectionTestData

    # 한국 시간 2026-12-28(월) 10:00 — config.time_zone = "Seoul"(DSH-001)
    NOW = Time.zone.local(2026, 12, 28, 10, 0, 0)

    def setup
      travel_to NOW
      @post = create_post!
    end

    def teardown
      travel_back
    end

    def query
      ReciprocalVisits::AccountsQuery.new(now: NOW).call
    end

    def comment(username:, at:, post: @post)
      create_comment!(post: post, username: username, created_at: at)
    end

    test "기록이 없는 계정은 대기로 판정하고 마지막 댓글 정보를 담는다" do
      comment(username: "foodie1", at: NOW - 1.hour)

      row = query.rows.sole
      assert_equal "foodie1", row.username
      assert_equal :pending, row.status
      assert_equal 1, row.comments_count
      assert_equal NOW - 1.hour, row.last_commented_at
      assert_nil row.reciprocated_at
    end

    test "완료 시각이 마지막 댓글보다 같거나 나중이면 완료로 판정한다" do
      comment(username: "foodie1", at: NOW - 2.hours)
      ReciprocalVisit.mark_done!("foodie1", at: NOW - 2.hours)

      assert_equal :done, query.rows.sole.status
    end

    test "완료 후 새 댓글을 달면 자동으로 다시 대기가 된다(계당 1행 — 9.6 핵심 규칙)" do
      comment(username: "foodie1", at: NOW - 2.hours)
      ReciprocalVisit.mark_done!("foodie1", at: NOW - 1.hour)
      comment(username: "foodie1", at: NOW - 30.minutes)

      row = query.rows.sole
      assert_equal :pending, row.status
      assert_equal 2, row.comments_count
      assert_equal NOW - 30.minutes, row.last_commented_at
      assert_equal 1, query.pending_count
    end

    test "30일 경계 — 29일 전 댓글은 포함하고 30일보다 오래된 댓글만 있으면 목록에서 빠진다" do
      comment(username: "fresh1", at: NOW - 29.days)

      assert_equal "fresh1", query.rows.sole.username

      InstagramComment.delete_all
      comment(username: "old1", at: NOW - 31.days)

      assert_empty query.rows
      assert_equal 0, query.pending_count
    end

    test "30일 이전 댓글은 집계에서 제외되고 이후 댓글만 센다" do
      comment(username: "foodie1", at: NOW - 31.days)
      comment(username: "foodie1", at: NOW - 1.hour)

      row = query.rows.sole
      assert_equal 1, row.comments_count
    end

    test "username이 없는 댓글(빈 값)은 유령 행을 만들지 않고 제외한다" do
      create_comment!(post: @post, username: "", created_at: NOW - 1.hour)

      assert_empty query.rows
      assert_equal 0, query.pending_count
    end

    test "방문자가 지운 댓글은 집계에서 빠진다 — 삭제분이 유일하면 계정 자체가 목록에서 빠진다" do
      comment(username: "gone1", at: NOW - 2.hours)
      InstagramComment.update_all(deleted_on_instagram: true)
      comment(username: "stay1", at: NOW - 1.hour)

      assert_equal %w[stay1], query.rows.map(&:username)
      assert_equal 1, query.pending_count
    end

    test "운영자 댓글(author_kind owner)은 코드로 방어해 제외한다" do
      comment(username: "visitor1", at: NOW - 1.hour)
      create_comment!(post: @post, username: "tester", author_kind: "owner", created_at: NOW - 30.minutes)

      assert_equal "visitor1", query.rows.sole.username
    end

    test "대댓글(parent가 있는 행)은 목록 대상이 아니다 — 최상위 댓글만" do
      parent = comment(username: "foodie1", at: NOW - 1.hour)
      create_comment!(post: @post, parent: parent, username: "foodie1", created_at: NOW - 30.minutes)

      row = query.rows.sole
      assert_equal 1, row.comments_count
    end

    test "pending_count는 대기 상태만 센다" do
      comment(username: "a1", at: NOW - 1.hour)
      comment(username: "b1", at: NOW - 2.hours)
      comment(username: "c1", at: NOW - 3.hours)
      ReciprocalVisit.mark_done!("c1", at: NOW - 3.hours)

      assert_equal 2, query.pending_count
    end

    test "빈 목록 — 30일 내 댓글이 없으면 rows도 pending_count도 비어 있다" do
      assert_empty query.rows
      assert_equal 0, query.pending_count
    end

    test "정렬은 대기 먼저, 대기 안에서는 마지막 댓글 오름차순(오래된 댓글부터 — 가장 밀린 계정부터)이다" do
      comment(username: "old_pending", at: NOW - 3.hours)
      comment(username: "new_pending", at: NOW - 1.hour)
      comment(username: "done_one", at: NOW - 2.hours)
      ReciprocalVisit.mark_done!("done_one", at: NOW - 2.hours)

      assert_equal %w[old_pending new_pending done_one], query.rows.map(&:username)
    end

    test "마지막 댓글의 게시글 캡션·permalink를 함께 담는다" do
      post = create_post!(caption: "고기파티 🥩", permalink: "https://www.instagram.com/p/xyz/")
      comment(username: "foodie1", at: NOW - 2.hours)
      comment(username: "foodie1", at: NOW - 1.hour, post: post)

      row = query.rows.sole
      assert_equal "고기파티 🥩", row.post_caption
      assert_equal "https://www.instagram.com/p/xyz/", row.post_permalink
      assert_equal NOW - 1.hour, row.last_commented_at
    end

    test "recent_comments는 최신순이고 게시글 캡션을 함께 담는다" do
      post = create_post!(caption: "파스타 🍝")
      comment(username: "foodie1", at: NOW - 3.hours)
      comment(username: "foodie1", at: NOW - 2.hours, post: post)
      create_comment!(post: @post, username: "foodie1", text: "맛있어요!", created_at: NOW - 1.hour)

      row = query.rows.sole
      assert_equal 3, row.recent_comments.size
      assert_equal NOW - 1.hour, row.recent_comments.first.at
      assert_equal "맛있어요!", row.recent_comments.first.text
      assert_equal "파스타 🍝", row.recent_comments.second.post_caption
      assert_nil row.recent_comments.third.post_caption
    end

    test "댓글 1건 계정도 recent_comments Struct를 정상 채운다" do
      comment(username: "foodie1", at: NOW - 1.hour)

      recent = query.rows.sole.recent_comments
      assert_equal 1, recent.size
      assert_equal NOW - 1.hour, recent.first.at
    end
  end
end
