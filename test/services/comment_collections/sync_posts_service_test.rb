# frozen_string_literal: true

require "test_helper"

class CommentCollections::SyncPostsServiceTest < ActiveSupport::TestCase
  setup do
    travel_to Time.current
    @connection = create_connection!
    @state = CollectionState.current
  end

  teardown do
    travel_back
    WebMock.reset!
  end

  def run_sync(client, posted_since: 30.days.ago)
    CommentCollections::SyncPostsService.new(
      connection: @connection, client: client, state: @state, posted_since: posted_since
    ).call
  end

  test "게시글 목록을 게시글 행으로 저장하고 최신순 목록을 돌려준다" do
    # COL-003 — 정상
    newer = CollectionTestData.media_item(id: "m-new", comments_count: 2, timestamp: 1.day.ago)
    older = CollectionTestData.media_item(id: "m-old", comments_count: 5, timestamp: 5.days.ago)
    client = CollectionTestData::FakeCollectionClient.new(media_pages: [ CollectionTestData.paged([ newer, older ]) ])

    entries = run_sync(client)

    assert_equal 2, entries.size
    assert_equal "m-new", entries.first.post.instagram_media_id # 최신순
    assert_equal 2, entries.first.api_comments_count
    assert_equal 1, client.calls_for(:media_list).size
    saved = InstagramPost.find_by!(instagram_media_id: "m-new")
    assert_equal CollectionTestData.account_id, saved.instagram_account_id
    assert_equal "캡션", saved.caption
    assert_nil saved.comments_count # 목록 값으로 덮지 않는다 — 변경 감지 기준선 보호(COL-007)
  end

  test "같은 게시글 ID는 두 번 저장하지 않고 기존 행을 갱신한다" do
    # COL-002 — 게시글 유일성, 멱등
    item = CollectionTestData.media_item(id: "m-1", comments_count: 3)
    item["caption"] = "첫 캡션"
    run_sync(CollectionTestData::FakeCollectionClient.new(media_pages: [ CollectionTestData.paged([ item ]) ]))
    item["caption"] = "바뀐 캡션"
    run_sync(CollectionTestData::FakeCollectionClient.new(media_pages: [ CollectionTestData.paged([ item ]) ]))

    assert_equal 1, InstagramPost.where(instagram_media_id: "m-1").count
    assert_equal "바뀐 캡션", InstagramPost.find_by!(instagram_media_id: "m-1").caption
  end

  test "대상 기간 밖 게시글과 스토리는 저장하지 않고, 정확히 기간 시작인 게시글은 포함한다" do
    # COL-003 — 경계·예외
    boundary = CollectionTestData.media_item(id: "m-boundary", timestamp: 30.days.ago) # 경계 — 포함
    outside = CollectionTestData.media_item(id: "m-outside", timestamp: 30.days.ago - 1.second) # 기간 밖
    story = CollectionTestData.media_item(id: "m-story", timestamp: 1.day.ago, media_product_type: "STORY")
    inside = CollectionTestData.media_item(id: "m-inside", timestamp: 1.day.ago)
    client = CollectionTestData::FakeCollectionClient.new(
      media_pages: [ CollectionTestData.paged([ inside, boundary, outside, story ]) ]
    )

    entries = run_sync(client)

    assert_equal %w[ m-inside m-boundary ], entries.map { |e| e.post.instagram_media_id }
    assert_not InstagramPost.exists?(instagram_media_id: "m-outside")
    assert_not InstagramPost.exists?(instagram_media_id: "m-story")
  end

  test "API since는 대상 기간 시작 1일 전이다" do
    # COL-003 — 경계 여유(WINDOW_MARGIN)
    client = CollectionTestData::FakeCollectionClient.new(media_pages: [ CollectionTestData.paged([]) ])
    run_sync(client, posted_since: 30.days.ago)

    call = client.calls_for(:media_list).first
    assert_equal (30.days.ago - 1.day).to_i, call[:since]
  end

  test "게시글 목록은 최대 3페이지까지 조회한다" do
    # 10.1.1 — MAX_MEDIA_PAGES
    pages = 3.times.map { |i| CollectionTestData.paged([ CollectionTestData.media_item(id: "m-#{i}") ], next_after: "cur#{i}") }
    client = CollectionTestData::FakeCollectionClient.new(media_pages: pages)

    run_sync(client)

    calls = client.calls_for(:media_list)
    assert_equal 3, calls.size
    assert_nil calls[0][:after]
    assert_equal "cur0", calls[1][:after] # 커서 값만 쓴다
    assert_equal "cur1", calls[2][:after]
  end

  test "paging.next URL의 토큰은 어떤 열에도 저장하지 않는다" do
    # SEC-004
    page = CollectionTestData.paged([ CollectionTestData.media_item(id: "m-1") ], next_after: "cur1")
    client = CollectionTestData::FakeCollectionClient.new(media_pages: [ page, CollectionTestData.paged([]) ])

    run_sync(client)

    InstagramPost.find_each do |post|
      post.attributes.each_value do |value|
        assert_not_includes value.to_s, CollectionTestData::NEXT_URL_TOKEN_MARKER
        assert_not_includes value.to_s, ConnectionTestData::FAKE_TOKEN_1
      end
    end
  end

  test "게시글 목록의 호출 한도 초과는 멈춤으로 바꾼다" do
    # COL-004 — 예외
    client = CollectionTestData::FakeCollectionClient.new(
      fail_on: [ [ :media_list, Instagram::RateLimitError.new("한도 초과", code: 4, regain_access_in: 7) ] ]
    )

    assert_raises(CommentCollections::Paused) { run_sync(client) }

    assert_equal 7.minutes.from_now, @state.reload.paused_until
    assert_equal "rate_limited", @state.pause_reason
  end

  test "게시글 목록의 토큰 무효는 연결 오류 기록과 봇 정지로 이어진다" do
    # ACC-005·RPL-010 — 예외
    enable_bot!
    client = CollectionTestData::FakeCollectionClient.new(
      fail_on: [ [ :media_list, Instagram::InvalidTokenError.new("토큰 만료", code: 190) ] ]
    )

    assert_raises(CommentCollections::ConnectionBroken) { run_sync(client) }

    assert_equal "error", @connection.reload.status
    assert_not BotSetting.current.enabled?
  end

  test "주기 시작 뒤 토큰이 교체됐으면 연결을 끊긴 것으로 기록하지 않는다" do
    # ACC-007 — 옛 토큰 오류는 옛 토큰의 것(메모리의 연결 행은 시작 시점 값, DB는 교체된 값)
    stale = InstagramConnection.find(@connection.id) # 서비스에 넘길 시작 시점 값
    InstagramConnection.where(id: stale.id).update_all(token_issued_at: 1.minute.ago) # rubocop:disable Rails/SkipsModelValidations
    client = CollectionTestData::FakeCollectionClient.new(
      fail_on: [ [ :media_list, Instagram::InvalidTokenError.new("토큰 만료", code: 190) ] ]
    )

    assert_raises(CommentCollections::ConnectionBroken) do
      CommentCollections::SyncPostsService.new(
        connection: stale, client: client, state: @state, posted_since: 30.days.ago
      ).call
    end

    assert_equal "active", stale.reload.status
  end
end
