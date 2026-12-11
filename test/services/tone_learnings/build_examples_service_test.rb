# frozen_string_literal: true

require "test_helper"

module ToneLearnings
  class BuildExamplesServiceTest < ActiveSupport::TestCase
    include ConnectionTestData

    def setup
      @connection = create_connection!
      @client = CollectionTestData::FakeCollectionClient.new
    end

    def service(now: Time.current, state: CollectionState.current, client: @client)
      ToneLearnings::BuildExamplesService.new(connection: @connection, client: client, state: state, now: now)
    end

    # 게시글 1개짜리 목록 페이지 — 각 게시글의 comments_count는 1로 응답한다(변경 조회를 일으킨다).
    def single_media_page(posts)
      [ CollectionTestData.paged(posts.map { |post| CollectionTestData.media_item(id: post.instagram_media_id, comments_count: 1) }) ]
    end

    # API 대댓글 묶음이 붙은 최상위 댓글 1개 페이지. parent_id는 DB 행과 맞춰 기존 행 갱신로 간다.
    def parent_page(post, parent_id:, replies: [], parent_text: "방문자 댓글", parent_username: "visitor1")
      parent = CollectionTestData.comment_item(id: parent_id, text: parent_text, username: parent_username, replies: replies)
      { post.instagram_media_id => [ CollectionTestData.paged([ parent ]) ] }
    end

    def stub_scan_for(post, parent_id:, replies: [], parent_text: "방문자 댓글", parent_username: "visitor1")
      CollectionTestData::FakeCollectionClient.new(
        media_pages: single_media_page([ post ]),
        comment_pages: parent_page(post, parent_id: parent_id, replies: replies,
                                   parent_text: parent_text, parent_username: parent_username)
      )
    end

    def assert_pair(comment_text, reply_text, replied_at: nil)
      example = ToneExample.find_by(reply_text: reply_text)
      assert example, "reply_text가 #{reply_text}인 쌍이 없다"
      assert_equal comment_text, example.comment_text
      assert_equal reply_text, example.reply_text
      assert_in_delta replied_at, example.replied_at, 1.second if replied_at
      example
    end

    test "방문자 최상위 댓글에 계정주인이 단 대댓글로 쌍을 만든다" do
      # LRN-001 — 정상
      post = CollectionTestData.create_post!
      replied_at = 30.minutes.ago
      @client = stub_scan_for(post, parent_id: "c-top", replies: [
        CollectionTestData.reply_item(id: "r-ok", text: "감사합니다", timestamp: replied_at)
      ])

      result = service.call

      assert_equal 1, result.post_count
      assert_equal 1, result.example_count
      assert_pair("방문자 댓글", "감사합니다", replied_at: replied_at)
    end

    test "계정주인 대댓글 1건이 1쌍이다 — 한 댓글에 대댓글 3개면 3쌍" do
      # LRN-001 — 경계
      post = CollectionTestData.create_post!
      replies = 3.times.map { |i| CollectionTestData.reply_item(id: "r#{i}", text: "답글#{i}") }
      @client = stub_scan_for(post, parent_id: "c-top", replies: replies)

      result = service.call

      assert_equal 1, result.post_count
      assert_equal 3, result.example_count
      assert_equal [ "답글0", "답글1", "답글2" ], ToneExample.order(:id).pluck(:reply_text)
    end

    test "봇 답글과 방문자가 단 대댓글은 쌍에서 제외한다" do
      # LRN-001·002 — 예외. 봇 답글은 author_kind = 'bot' 행이라 어떤 경우에도 제외된다(본문을 바꿔도).
      post = CollectionTestData.create_post!
      parent = CollectionTestData.create_comment!(post: post, instagram_comment_id: "c-top")
      CollectionTestData.create_owner_reply!(parent: parent, text: "정상 답글", instagram_comment_id: "r-ok")
      create_bot_reply!(parent: parent, text: "봇이 보낸 답글", instagram_comment_id: "r-bot")
      CollectionTestData.create_comment!(post: post, parent: parent, username: "visitor2",
                                         text: "방문자 대댓글", instagram_comment_id: "r-vis")
      @client = stub_scan_for(post, parent_id: "c-top", replies: [
        CollectionTestData.reply_item(id: "r-ok", text: "정상 답글"),
        CollectionTestData.reply_item(id: "r-bot", text: "봇이 보낸 답글"),
        CollectionTestData.reply_item(id: "r-vis", text: "방문자 대댓글", username: "visitor2")
      ])

      result = service.call

      assert_equal 1, result.example_count
      assert_pair("방문자 댓글", "정상 답글")
      # 새로고침이 지나가도 봇 답글 행의 작성자 구분은 덮이지 않는다(LRN-002)
      assert_equal "bot", InstagramComment.find_by(instagram_comment_id: "r-bot").author_kind
    end

    test "계정주인 최상위 댓글에 달린 계정주인 대댓글은 쌍이 아니다" do
      # LRN-001 — 예외
      post = CollectionTestData.create_post!
      @client = stub_scan_for(post, parent_id: "c-top", parent_text: "계정주인 글댓글",
                              parent_username: CollectionTestData::OWNER_USERNAME, replies: [
        CollectionTestData.reply_item(id: "r-self", text: "자문자답")
      ])

      result = service.call

      assert_equal 0, result.example_count
    end

    test "삭제된 대댓글·상위 댓글은 쌍에서 뺀다(17장 #13 임시 기준)" do
      # 17장 #13 — 새로고침에서 삭제 확인된 행(deleted_on_instagram)은 제외한다
      post = CollectionTestData.create_post!
      kept = CollectionTestData.create_comment!(post: post, instagram_comment_id: "c-kept")
      CollectionTestData.create_owner_reply!(parent: kept, text: "남는 답글", instagram_comment_id: "r-kept")
      gone = CollectionTestData.create_comment!(post: post, instagram_comment_id: "c-gone",
                                                deleted_on_instagram: true)
      CollectionTestData.create_owner_reply!(parent: gone, text: "삭제된 답글", instagram_comment_id: "r-gone",
                                             deleted_on_instagram: true)
      @client = stub_scan_for(post, parent_id: "c-kept", replies: [
        CollectionTestData.reply_item(id: "r-kept", text: "남는 답글")
      ])

      result = service.call

      assert_equal 1, result.example_count
      assert_pair("방문자 댓글", "남는 답글")
    end

    test "작성 시각이 없는 계정주인 대댓글은 쌍에서 빠지고 학습은 실패하지 않는다" do
      # MINOR 3 · 11.2 — commented_at이 nil이면 replied_at NOT NULL 제약에 걸린다 — 그 쌍만 건너뛴다
      post = CollectionTestData.create_post!
      parent = CollectionTestData.create_comment!(post: post, instagram_comment_id: "c-top")
      CollectionTestData.create_owner_reply!(parent: parent, text: "시각 없는 답글", instagram_comment_id: "r-no-time",
                                             commented_at: nil)
      CollectionTestData.create_owner_reply!(parent: parent, text: "시각 있는 답글", instagram_comment_id: "r-ok")
      @client = stub_scan_for(post, parent_id: "c-top", replies: [
        CollectionTestData.reply_item(id: "r-no-time", text: "시각 없는 답글"),
        CollectionTestData.reply_item(id: "r-ok", text: "시각 있는 답글")
      ])

      result = service.call

      assert_equal 1, result.example_count
      assert_pair("방문자 댓글", "시각 있는 답글")
      assert_nil InstagramComment.find_by(instagram_comment_id: "r-no-time").commented_at
    end

    test "본문이 빈 행은 쌍에서 뺀다" do
      # LRN-001 — 예외
      blank_post = CollectionTestData.create_post!
      ok_post = CollectionTestData.create_post!
      @client = CollectionTestData::FakeCollectionClient.new(
        media_pages: [ CollectionTestData.paged(
          [ CollectionTestData.media_item(id: blank_post.instagram_media_id, comments_count: 1),
            CollectionTestData.media_item(id: ok_post.instagram_media_id, comments_count: 1) ]
        ) ],
        comment_pages: {
          blank_post.instagram_media_id => [ CollectionTestData.paged(
            [ CollectionTestData.comment_item(id: "p1", text: "", replies: [ CollectionTestData.reply_item(id: "r1", text: "빈 댓글의 답글") ]) ]
          ) ],
          ok_post.instagram_media_id => [ CollectionTestData.paged(
            [ CollectionTestData.comment_item(id: "p2", text: "본문 있는 댓글", replies: [
              CollectionTestData.reply_item(id: "r2", text: ""),
              CollectionTestData.reply_item(id: "r3", text: "빈 답글 제외")
            ]) ]
          ) ]
        }
      )

      result = service.call

      assert_equal 1, result.example_count
      assert_pair("본문 있는 댓글", "빈 답글 제외")
    end

    test "이번 학습 범위 밖 게시글의 쌍은 만들지 않는다(LRN-009)" do
      # LRN-009 — 학습 범위 한정
      in_range = CollectionTestData.create_post!
      out_of_range = CollectionTestData.create_post!
      CollectionTestData.create_example_pair!(post: out_of_range, reply_text: "범위 밖 답글")
      @client = stub_scan_for(in_range, parent_id: "c-top", replies: [
        CollectionTestData.reply_item(id: "r1", text: "범위 안 답글")
      ])

      result = service.call

      assert_equal 1, result.example_count
      assert_not ToneExample.exists?(reply_text: "범위 밖 답글")
      assert_pair("방문자 댓글", "범위 안 답글")
    end

    test "매 학습마다 이전 쌍을 지우고 통째로 다시 만든다" do
      # 11.2 — 학습 예시 재생성(멱등)
      CollectionTestData.create_example_pair!(reply_text: "이전 학습의 답글")
      post = CollectionTestData.create_post!
      make_client = -> {
        stub_scan_for(post, parent_id: "c-top", replies: [
          CollectionTestData.reply_item(id: "r1", text: "이번 답글")
        ])
      }

      @client = make_client.call
      result = service.call

      assert_equal 1, result.example_count
      assert_not ToneExample.exists?(reply_text: "이전 학습의 답글")
      assert_pair("방문자 댓글", "이번 답글")

      # 같은 조건으로 다시 실행해도 쌍 수가 같다(멱등)
      result = service(client: make_client.call).call

      assert_equal 1, result.example_count
    end

    test "수집 진입점을 최근 30개 게시글·날짜 조건 없이 호출한다" do
      # LRN-009 · F3 구현 방식 — 댓글 수집 공개 진입점 재사용
      post = CollectionTestData.create_post!
      @client = stub_scan_for(post, parent_id: "c-top")

      service.call

      media_calls = @client.calls_for(:media_list)
      assert_equal 1, media_calls.size
      assert_nil media_calls.first[:since]   # 날짜 조건 없음 — 목록 조회는 최신순
      assert_equal ToneLearnings::LEARNING_POST_LIMIT, media_calls.first[:limit]
    end

    test "수집 진입점이 던진 Paused·ConnectionBroken은 그대로 전파된다" do
      # COL-004 · ACC-005 — 예외 전파
      @client = CollectionTestData::FakeCollectionClient.new(
        fail_on: [ [ :media_list, CommentCollections::Paused.new ] ]
      )
      assert_raises(CommentCollections::Paused) { service.call }

      @client = CollectionTestData::FakeCollectionClient.new(
        fail_on: [ [ :media_list, CommentCollections::ConnectionBroken.new ] ]
      )
      assert_raises(CommentCollections::ConnectionBroken) { service.call }
    end

    private

    # 봇 답글 행 — 수집은 API에서 bot 작성자를 만들지 않으므로 테스트에서 직접 만든다.
    def create_bot_reply!(parent:, text:, instagram_comment_id:)
      CollectionTestData.create_comment!(
        post: parent.instagram_post, parent: parent, username: CollectionTestData::OWNER_USERNAME,
        text: text, author_kind: "bot", instagram_comment_id: instagram_comment_id
      )
    end
  end
end
