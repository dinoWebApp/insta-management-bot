# frozen_string_literal: true

require "test_helper"

class CommentCollections::SyncRecentPostsServiceTest < ActiveSupport::TestCase
  setup do
    travel_to Time.current
    @connection = create_connection!
    @state = CollectionState.current
  end

  teardown do
    travel_back
    WebMock.reset!
  end

  def run_sync(client, post_limit: 30, bot_on: false)
    CommentCollections::SyncRecentPostsService.new(
      connection: @connection, client: client, state: @state, now: Time.current
    ).call(post_limit: post_limit, bot_on: bot_on)
  end

  test "멈춤 중이면 API를 호출하지 않고 Paused를 던진다" do
    # COL-004 — 학습 진입점도 멈춤을 존중한다
    @state.pause_for_rate_limit!(regain_access_in: 7, at: Time.current)
    client = CollectionTestData::FakeCollectionClient.new

    assert_raises(CommentCollections::Paused) { run_sync(client) }

    assert_empty client.calls
  end

  test "게시글 목록을 post_limit·since 없이 1페이지만 호출한다" do
    # LRN-006 — 학습은 최근 게시글 대상(기간 제한 없음)
    client = CollectionTestData::FakeCollectionClient.new(media_pages: [ CollectionTestData.paged([]) ])

    run_sync(client, post_limit: 12)

    calls = client.calls_for(:media_list)
    assert_equal 1, calls.size
    assert_equal 12, calls.first[:limit]
    assert_nil calls.first[:since]
  end

  test "댓글 수가 바뀐 게시글은 변경 조회, 새로고침이 필요하면 새로고침, 둘 다 아니면 건너뛴다" do
    # COL-007 — 학습 진입점의 모드 판정
    changed = CollectionTestData.create_post!(instagram_media_id: "m-change", comments_count: 3)
    refresh_needed = CollectionTestData.create_post!(instagram_media_id: "m-refresh", comments_count: 3, scanned_at: 2.hours.ago)
    skip_me = CollectionTestData.create_post!(instagram_media_id: "m-skip", comments_count: 3, scanned_at: 10.minutes.ago)
    client = CollectionTestData::FakeCollectionClient.new(
      media_pages: [ CollectionTestData.paged([
        CollectionTestData.media_item(id: "m-change", comments_count: 5, timestamp: 3.days.ago),
        CollectionTestData.media_item(id: "m-refresh", comments_count: 3, timestamp: 4.days.ago),
        CollectionTestData.media_item(id: "m-skip", comments_count: 3, timestamp: 5.days.ago)
      ]) ],
      comment_pages: { "m-change" => [ CollectionTestData.paged([ CollectionTestData.comment_item(id: "c1") ]) ],
                       "m-refresh" => [ CollectionTestData.paged([ CollectionTestData.comment_item(id: "c2") ]) ] }
    )

    result = run_sync(client)

    assert_equal 3, result.post_count
    assert_equal 2, result.scanned_posts # m-skip은 건너뛴다
    assert_equal 0, result.failed_posts
    assert_equal 2, result.comment_pages
    assert_equal 2, result.new_comments
    scanned_ids = [ changed.id, refresh_needed.id ]
    assert_equal 3, result.post_ids.size # LRN-009 — 학습 범위는 목록 전체
    assert_equal [ changed.id, refresh_needed.id, skip_me.id ].sort, result.post_ids.sort
    assert_equal 5, changed.reload.comments_count
    assert_equal Time.current, refresh_needed.reload.scanned_at
    assert_equal 10.minutes.ago, skip_me.reload.scanned_at # 건너뛴 게시글은 조회 시각이 그대로다
  end

  test "게시글 하나의 실패는 집계에만 반영되고 나머지는 계속한다" do
    # COL-008 — 학습 진입점
    broken = CollectionTestData.create_post!(instagram_media_id: "m-broken", comments_count: nil)
    fine = CollectionTestData.create_post!(instagram_media_id: "m-fine", comments_count: nil)
    client = CollectionTestData::FakeCollectionClient.new(
      media_pages: [ CollectionTestData.paged([
        CollectionTestData.media_item(id: "m-broken", comments_count: 1, timestamp: 3.days.ago),
        CollectionTestData.media_item(id: "m-fine", comments_count: 1, timestamp: 4.days.ago)
      ]) ],
      comment_pages: { "m-fine" => [ CollectionTestData.paged([ CollectionTestData.comment_item(id: "c1") ]) ] },
      fail_on: [ [ :comments, Instagram::TransientError.new("일시 오류") ] ]
    )

    result = run_sync(client)

    assert_equal 2, result.scanned_posts
    assert_equal 1, result.failed_posts
    assert_equal 1, result.new_comments
    assert_equal "transient", broken.reload.scan_error_code
    assert_equal 1, InstagramComment.where(instagram_post: fine).count
  end

  test "조회 중 호출 한도 초과는 Paused를 던진다" do
    # COL-004 — 예외
    client = CollectionTestData::FakeCollectionClient.new(
      fail_on: [ [ :media_list, Instagram::RateLimitError.new("한도 초과", code: 4, regain_access_in: 7) ] ]
    )

    assert_raises(CommentCollections::Paused) { run_sync(client) }

    assert_equal 7.minutes.from_now, @state.reload.paused_until
  end

  test "수집 주기가 잠금을 쥔 게시글은 조회하지 않고 건너뛴다(busy_posts)" do
    # M2 · COL-002·COL-009 — 학습과 수집 주기가 같은 게시글을 동시에 스캔하지 않게 한다
    target = CollectionTestData.create_post!(instagram_media_id: "m-locked", comments_count: 3, scanned_at: 2.hours.ago)
    client = CollectionTestData::FakeCollectionClient.new(
      media_pages: [ CollectionTestData.paged([
        CollectionTestData.media_item(id: "m-locked", comments_count: 5, timestamp: 3.days.ago)
      ]) ],
      comment_pages: { "m-locked" => [ CollectionTestData.paged([ CollectionTestData.comment_item(id: "c1") ]) ] }
    )
    @state.update!(locked_at: 2.minutes.ago) # 다른 실행(수집 주기)이 3분 안에 찍은 잠금

    result = run_sync(client)

    assert_equal 1, result.busy_posts # 잠금을 얻지 못해 건너뛴다
    assert_equal 0, result.scanned_posts
    assert_empty client.calls_for(:comments) # 조회하지 않는다
    assert_equal 2.hours.ago, target.reload.scanned_at
    assert_equal 2.minutes.ago, @state.reload.locked_at # 남의 잠금을 건드리지 않는다
  end

  test "각 게시글을 조회하는 동안 잠금을 얻고 조회가 끝나면 놓는다" do
    # M2 — 게시글 단위 잠금(3분 takeover 규약과 부딪히지 않게 짧게 쥔다)
    target = CollectionTestData.create_post!(instagram_media_id: "m-1", comments_count: 3, scanned_at: 2.hours.ago)
    client = CollectionTestData::FakeCollectionClient.new(
      media_pages: [ CollectionTestData.paged([
        CollectionTestData.media_item(id: "m-1", comments_count: 5, timestamp: 3.days.ago)
      ]) ],
      comment_pages: { "m-1" => [ CollectionTestData.paged([ CollectionTestData.comment_item(id: "c1") ]) ] }
    )

    result = run_sync(client)

    assert_equal 1, result.scanned_posts
    assert_equal 0, result.busy_posts
    assert_nil @state.reload.locked_at # 조회가 끝나면 잠금이 풀려 있다
    assert_equal Time.current, target.reload.scanned_at
  end

  test "잠금 시각은 조회 때의 시계로 찍어 오래 도는 학습의 잠금이 3분 뒤 takeover되지 않는다" do
    # COL-002 · COL-009 — 학습 시작 시각(now:)이 3분 넘게 지나도 게시글별 잠금은 새 시각으로 찍힌다
    CollectionTestData.create_post!(instagram_media_id: "m-1", comments_count: 3, scanned_at: 2.hours.ago)
    seen = []
    observing = Class.new(CollectionTestData::FakeCollectionClient) do
      define_method(:comments) do |**options|
        seen << CollectionState.first&.locked_at # 조회하는 동안 찍혀 있는 잠금 시각
        super(**options)
      end
    end
    client = observing.new(
      media_pages: [ CollectionTestData.paged([
        CollectionTestData.media_item(id: "m-1", comments_count: 5, timestamp: 3.days.ago)
      ]) ],
      comment_pages: { "m-1" => [ CollectionTestData.paged([ CollectionTestData.comment_item(id: "c1") ]) ] }
    )

    CommentCollections::SyncRecentPostsService.new(
      connection: @connection, client: client, state: @state, now: 10.minutes.ago # 학습이 이미 10분 돌고 있다
    ).call(post_limit: 30)

    assert_equal Time.current, seen.first # 시작 시각(10분 전)이 아니라 지금 시각으로 찍힌다
    assert_nil @state.reload.locked_at
  end
end
