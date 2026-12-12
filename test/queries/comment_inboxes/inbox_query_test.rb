# frozen_string_literal: true

require "test_helper"

module CommentInboxes
  # 댓글함 목록 쿼리(F8·9.3) — 상태 탭 7종 매핑·필터 조합·페이지네이션.
  # 데이터는 테스트에서 직접 심는다(픽스처 파일은 테이블 정리용 빈 파일).
  class InboxQueryTest < ActiveSupport::TestCase
    setup do
      @post = CollectionTestData.create_post!
    end

    def make_comment(**overrides)
      CollectionTestData.create_comment!(post: @post, **overrides)
    end

    def make_reply(comment, status:, mode: "auto", **overrides)
      InstagramReply.create!({
        instagram_comment_id: comment.id, status: status, text: "답글 문구", mode: mode
      }.merge(overrides))
    end

    def query(filters = {})
      InboxQuery.new(filters: filters, now: Time.current).call
    end

    # --- 상태 탭 7종 매핑(8.5) ---

    test "상태 탭 7종이 각 조건에 맞는 댓글만 센다(8.5 매핑)" do
      # 각 탭의 대표 행 + 탭 어디에도 없는 거절 전용 행 1건(전체에만 포함)
      make_reply(make_comment(username: "u_pending"), status: "pending", mode: "approval")
      make_reply(make_comment(username: "u_posted"), status: "rejected")
      make_reply(make_comment(username: "u_posted2"), status: "posted", instagram_reply_id: "ig-1", posted_at: 1.hour.ago)
      make_reply(make_comment(username: "u_hold"), status: "hold", hold_reason: "사실 단정 표현")
      make_reply(make_comment(username: "u_failed"), status: "failed", failure_kind: "unknown", failure_message: "생성 실패")
      make_comment(username: "u_skipped", skip_reason: "bot_off_period")
      make_comment(username: "u_unprocessed")
      owner_target = make_comment(username: "u_owner")
      CollectionTestData.create_owner_reply!(parent: owner_target)

      result = query
      assert_equal({
        "all" => 8, "pending_approval" => 1, "posted" => 1, "hold" => 1,
        "skipped" => 1, "failed" => 1, "unprocessed" => 1
      }, result.tab_counts)
      assert_equal 8, result.total_count
    end

    test "각 탭으로 조회하면 해당 상태의 댓글만 나오고 행 표시 상태가 매핑과 일치한다" do
      pending_c = make_comment
      make_reply(pending_c, status: "pending", mode: "approval")
      posted_c = make_comment
      make_reply(posted_c, status: "posted", instagram_reply_id: "ig-1", posted_at: 1.hour.ago)
      hold_c = make_comment
      make_reply(hold_c, status: "hold", hold_reason: "보류 사유")
      failed_c = make_comment
      make_reply(failed_c, status: "failed", failure_kind: "unknown")
      skipped_c = make_comment(skip_reason: "validity_expired")
      unprocessed_c = make_comment

      assert_equal [ pending_c.id ], query(status: "pending_approval").rows.map { it.comment.id }
      assert_equal [ posted_c.id ], query(status: "posted").rows.map { it.comment.id }
      assert_equal [ hold_c.id ], query(status: "hold").rows.map { it.comment.id }
      assert_equal [ failed_c.id ], query(status: "failed").rows.map { it.comment.id }
      assert_equal [ skipped_c.id ], query(status: "skipped").rows.map { it.comment.id }
      assert_equal [ unprocessed_c.id ], query(status: "unprocessed").rows.map { it.comment.id }

      assert_equal :pending, query(status: "pending_approval").rows.first.display_status
      assert_equal :posted, query(status: "posted").rows.first.display_status
      assert_equal :hold, query(status: "hold").rows.first.display_status
      assert_equal :failed, query(status: "failed").rows.first.display_status
      assert_equal :skipped, query(status: "skipped").rows.first.display_status
      assert_equal :unprocessed, query(status: "unprocessed").rows.first.display_status
    end

    test "행 표시 상태 우선순위 — 계정주인 답변이 최신 답글 상태보다, 답글 상태가 건너뜀보다 앞선다(8.5)" do
      # 답글이 있어도 계정주인 대댓글이 있으면 계정주인이 답변
      owner_first = make_comment
      make_reply(owner_first, status: "hold", hold_reason: "보류")
      CollectionTestData.create_owner_reply!(parent: owner_first)

      # skip_reason이 있어도 답글 행이 있으면 답글 상태를 표시
      skip_and_reply = make_comment(skip_reason: "bot_off_period")
      make_reply(skip_and_reply, status: "pending", mode: "approval")

      statuses = query.rows.to_h { |row| [ row.comment.id, row.display_status ] }
      assert_equal :owner_answered, statuses[owner_first.id]
      assert_equal :pending, statuses[skip_and_reply.id]
    end

    test "거절·삭제 이력 행은 남아 있고 화면 표시 상태는 최신 답글을 따른다(RPL-011 이력 보존)" do
      comment = make_comment
      make_reply(comment, status: "rejected")
      make_reply(comment, status: "posted", instagram_reply_id: "ig-2", posted_at: 1.hour.ago)

      result = query(status: "posted")
      assert_equal [ comment.id ], result.rows.map { it.comment.id }
      assert_equal 2, result.rows.first.replies.size # 이력 포함 전체 답글 행
      assert_equal :posted, result.rows.first.display_status
    end

    test "알 수 없는 상태 값은 전체로 처리한다" do
      make_comment
      result = query(status: "hacked")
      assert_equal 1, result.total_count
      assert_equal 1, result.tab_counts["all"]
    end

    # --- 기간 필터(DSH-001 · 9.3) ---

    test "오늘·어제·최근 7일 기간 필터가 created_at 기준으로 동작한다" do
      today = make_comment(created_at: Time.current - 2.hours)
      yesterday = make_comment(created_at: 1.day.ago - 2.hours)
      make_comment(created_at: 8.days.ago)

      assert_equal [ today.id ], query(period: "today").rows.map { it.comment.id }
      assert_equal [ yesterday.id ], query(period: "yesterday").rows.map { it.comment.id }
      assert_equal [ today.id, yesterday.id ].sort, query(period: "week").rows.map { it.comment.id }.sort
    end

    test "직접 지정 기간은 from·to 경계 날짜를 포함한다" do
      now = Time.current
      from_start = make_comment(created_at: now.beginning_of_day)                      # from 00:00:00 포함
      to_end = make_comment(created_at: 2.days.from_now.end_of_day - 1.second)         # to 23:59:59 포함
      make_comment(created_at: 3.days.from_now.end_of_day - 1.second)                  # to 이후 제외
      make_comment(created_at: 2.days.ago)                                             # from 이전 제외

      result = query(period: "custom", from: now.to_date.to_s, to: (now + 2.days).to_date.to_s)
      assert_equal [ from_start.id, to_end.id ].sort, result.rows.map { it.comment.id }.sort
    end

    test "직접 지정에서 from·to 한쪽만 있으면 열린 구간으로, 날짜 형식이 잘못되면 필터 없이 전체를 돌려준다" do
      early = make_comment(created_at: 10.days.ago)
      late = make_comment(created_at: 5.days.ago)

      assert_equal [ late.id ], query(period: "custom", from: 7.days.ago.to_date.to_s).rows.map { it.comment.id }
      assert_equal [ early.id ], query(period: "custom", to: 7.days.ago.to_date.to_s).rows.map { it.comment.id }

      # 경계 예외 — 파싱 불가 값은 조건에서 뺀다
      assert_equal 2, query(period: "custom", from: "not-a-date", to: "").total_count
    end

    # --- 게시글·검색 필터(9.3) ---

    test "게시글 필터는 해당 게시글의 최상위 댓글만 돌려준다" do
      other_post = CollectionTestData.create_post!
      mine = make_comment(post: @post)
      make_comment(post: other_post)

      assert_equal [ mine.id ], query(instagram_post_id: @post.id).rows.map { it.comment.id }
    end

    test "검색은 작성자 아이디·댓글 내용 부분 일치로 걸러낸다" do
      by_name = make_comment(username: "design_lover", text: "좋아요")
      by_text = make_comment(username: "visitor9", text: "자세히 알고 싶어요")
      make_comment(username: "visitor8", text: "다른 주제")

      assert_equal [ by_name.id ], query(q: "design").rows.map { it.comment.id }
      assert_equal [ by_text.id ], query(q: "자세히").rows.map { it.comment.id }
      assert_equal 2, query(q: "  visitor  ").total_count # 공백 제거 후 부분 일치(username 접두)
    end

    test "상태·기간·검색을 동시에 조합해 좁힌다" do
      hit = make_comment(username: "visitor1", text: "문의드립니다", created_at: Time.current - 1.hour)
      make_reply(hit, status: "pending", mode: "approval")
      make_comment(username: "visitor1", text: "문의드립니다", created_at: 8.days.ago)       # 기간 밖
      old_pending = make_comment(username: "visitor1", text: "문의드립니다")                  # 다른 상태
      make_reply(old_pending, status: "hold", hold_reason: "보류")

      result = query(status: "pending_approval", period: "today", q: "문의")
      assert_equal [ hit.id ], result.rows.map { it.comment.id }
    end

    # --- 페이지네이션·정렬 ---

    test "51건 중 1페이지는 최신 50건, 2페이지는 나머지 1건을 최신순으로 돌려준다" do
      earliest = nil
      51.times do |i|
        comment = make_comment(commented_at: 2.hours.ago + i.minutes, created_at: 2.hours.ago + i.minutes)
        earliest = comment if i.zero?
      end

      page1 = query(page: 1)
      assert_equal 50, page1.rows.size
      assert_equal 51, page1.total_count
      assert page1.has_next
      assert_not_includes page1.rows.map { it.comment.id }, earliest.id # 가장 오래된 행은 2페이지

      page2 = query(page: 2)
      assert_equal 1, page2.rows.size
      assert_equal earliest.id, page2.rows.first.comment.id
      assert_not page2.has_next

      # 최신순 정렬 — commented_at 내림차순
      commented_ats = page1.rows.map { it.comment.commented_at }
      assert_equal commented_ats.sort.reverse, commented_ats

      # 경계 — page=0·음수는 1페이지로 본다
      assert_equal 1, query(page: 0).page
      assert_equal 1, query(page: -3).page
    end

    test "대댓글과 계정주인 대댓글은 목록에서 제외한다(최상위 댓글 1행 단위)" do
      parent = make_comment
      CollectionTestData.create_comment!(parent: parent) # 방문자 대댓글
      CollectionTestData.create_owner_reply!(parent: parent)

      result = query
      assert_equal 1, result.total_count
      assert_equal parent.id, result.rows.first.comment.id
    end
  end
end
