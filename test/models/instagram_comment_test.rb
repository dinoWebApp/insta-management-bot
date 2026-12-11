# frozen_string_literal: true

require "test_helper"

class InstagramCommentTest < ActiveSupport::TestCase
  setup do
    travel_to Time.current
  end

  teardown do
    travel_back
    WebMock.reset!
  end

  test "instagram_comment_id가 없거나 중복이면 저장하지 않는다" do
    # COL-002 — 같은 댓글 중복 저장 금지
    post = CollectionTestData.create_post!
    comment = InstagramComment.new(instagram_post: post, instagram_comment_id: nil, author_kind: "visitor")
    assert comment.invalid?
    assert comment.errors.of_kind?(:instagram_comment_id, :blank)

    existing = CollectionTestData.create_comment!(post: post)
    duplicate = InstagramComment.new(instagram_post: post, instagram_comment_id: existing.instagram_comment_id,
                                     author_kind: "visitor")
    assert duplicate.invalid?
    assert duplicate.errors.of_kind?(:instagram_comment_id, :taken)
  end

  test "author_kind는 visitor·owner·bot만 허용한다" do
    # 11.2 — 작성자 구분
    post = CollectionTestData.create_post!
    comment = InstagramComment.new(instagram_post: post, instagram_comment_id: "c-bad", author_kind: "stranger")
    assert comment.invalid?
    assert comment.errors.of_kind?(:author_kind, :inclusion)

    %w[visitor owner bot].each do |kind|
      assert CollectionTestData.create_comment!(post: post, author_kind: kind).valid?
    end
  end

  test "derive_author_kind는 @와 대소문자를 무시하고 계정주인을 구분한다" do
    # F4 — 작성자 구분
    assert_equal "owner", InstagramComment.derive_author_kind(username: "tester", owner_username: "tester")
    assert_equal "owner", InstagramComment.derive_author_kind(username: "@Tester", owner_username: "tester")
    assert_equal "owner", InstagramComment.derive_author_kind(username: "TESTER", owner_username: "@tester")
    assert_equal "visitor", InstagramComment.derive_author_kind(username: "visitor1", owner_username: "tester")
    assert_equal "visitor", InstagramComment.derive_author_kind(username: "tester2", owner_username: "tester")
    assert_equal "visitor", InstagramComment.derive_author_kind(username: nil, owner_username: "tester")
  end

  test "reply?는 대댓글만 참이고 owner_reply?는 계정주인 대댓글만 참이다" do
    # LRN-001 — 계정주인 대댓글 판별
    post = CollectionTestData.create_post!
    parent = CollectionTestData.create_comment!(post: post)
    owner_reply = CollectionTestData.create_owner_reply!(parent: parent)
    visitor_reply = CollectionTestData.create_comment!(parent: parent)

    assert_not parent.reply?
    assert owner_reply.reply?
    assert owner_reply.owner_reply?
    assert visitor_reply.reply?
    assert_not visitor_reply.owner_reply?
  end

  test "top_level·visible·by_kind 스코프가 조건에 맞는 행만 돌려준다" do
    # 11.2 — 조회 보조
    post = CollectionTestData.create_post!
    top = CollectionTestData.create_comment!(post: post)
    deleted = CollectionTestData.create_comment!(post: post, deleted_on_instagram: true)
    owner_reply = CollectionTestData.create_owner_reply!(parent: top)

    assert_includes InstagramComment.top_level, top
    assert_not_includes InstagramComment.top_level, owner_reply
    assert_includes InstagramComment.visible, top
    assert_not_includes InstagramComment.visible, deleted
    assert_includes InstagramComment.by_kind("owner"), owner_reply
  end
end
