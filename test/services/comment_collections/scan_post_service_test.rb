# frozen_string_literal: true

require "test_helper"

class CommentCollections::ScanPostServiceTest < ActiveSupport::TestCase
  setup do
    travel_to Time.current
    @connection = create_connection!
    @state = CollectionState.current
    @post = CollectionTestData.create_post!(instagram_media_id: "m-1")
  end

  teardown do
    travel_back
    WebMock.reset!
  end

  def run_scan(client, mode: :refresh, max_pages: 5, bot_on: false, api_comments_count: nil)
    CommentCollections::ScanPostService.new(
      client: client, connection: @connection, state: @state, now: Time.current
    ).call(post: @post, mode: mode, api_comments_count: api_comments_count,
           max_pages: max_pages, bot_on: bot_on)
  end

  def comment_item(id, replies: nil, username: "visitor1")
    CollectionTestData.comment_item(id: id, text: "#{id} 내용", username: username,
                                    timestamp: 10.minutes.ago, replies: replies)
  end

  # n번째 comments 호출에서만 오류를 던지는 가짜 — 실패 페이지 커서(COL-008) 재현용.
  def second_call_failing_client(pages, error)
    base = CollectionTestData::FakeCollectionClient.new(comment_pages: { "m-1" => pages })
    calls = 0
    base.define_singleton_method(:comments) do |media_id:, **options|
      calls += 1
      raise error if calls == 2

      CollectionTestData::FakeCollectionClient.instance_method(:comments).bind_call(self, media_id: media_id, **options)
    end
    base
  end

  test "댓글 페이지를 끝까지 읽어 저장하고 완료로 끝난다" do
    # COL-002 — 정상
    client = CollectionTestData::FakeCollectionClient.new(comment_pages: {
      "m-1" => [ CollectionTestData.paged([ comment_item("c1") ], next_after: "cur1"),
                 CollectionTestData.paged([ comment_item("c2") ]) ]
    })

    result = run_scan(client)

    assert_equal "completed", result.outcome
    assert_equal 2, result.pages
    assert_equal 2, result.new_comments
    assert_equal 2, InstagramComment.where(instagram_post: @post).count
    assert_equal Time.current, @post.reload.scanned_at
    assert_nil @post.scan_cursor
  end

  test "같은 응답을 두 번 줘도 행 수가 늘지 않는다" do
    # COL-002 — 멱등
    page = CollectionTestData.paged([ comment_item("c1") ])
    client = CollectionTestData::FakeCollectionClient.new(comment_pages: { "m-1" => [ page, page.dup ] })

    run_scan(client)
    run_scan(client)

    assert_equal 1, InstagramComment.where(instagram_post: @post).count
  end

  test "이미 있는 댓글 행은 본문·좋아요·숨김·last_seen_at만 갱신하고 작성자 구분·봇 켜짐·처음 수집 시각·상위는 덮지 않는다" do
    # LRN-002 — 계약(3단계가 의존하는 열 보호)
    existing = CollectionTestData.create_comment!(post: @post, instagram_comment_id: "c1",
                                                  username: "visitor1", author_kind: "bot",
                                                  collected_with_bot_on: true, created_at: 3.days.ago,
                                                  commented_at: 3.days.ago, last_seen_at: 3.days.ago)
    item = CollectionTestData.comment_item(id: "c1", text: "고친 내용", username: "visitor9",
                                           timestamp: 10.minutes.ago)
    client = CollectionTestData::FakeCollectionClient.new(comment_pages: { "m-1" => [ CollectionTestData.paged([ item ]) ] })

    result = run_scan(client, bot_on: false)

    existing.reload
    assert_equal "고친 내용", existing.text
    assert_equal "bot", existing.author_kind # 덮지 않는다
    assert existing.collected_with_bot_on?
    assert_equal 3.days.ago.to_date, existing.created_at.to_date
    assert_equal 3.days.ago.to_date, existing.commented_at.to_date
    assert_nil existing.parent_id
    assert_equal "visitor1", existing.username
    assert_in_delta Time.current, existing.last_seen_at, 1.second
    assert_equal 0, result.new_comments # 이미 있는 행은 새 행으로 세지 않는다
  end

  test "작성자 구분은 @와 대소문자를 무시하고, 처음 저장할 때 봇 켜짐 여부를 기록한다" do
    # COL-001 · F4 — collected_with_bot_on
    owner_item = CollectionTestData.comment_item(id: "c-owner", username: "@Tester")
    visitor_item = CollectionTestData.comment_item(id: "c-visitor", username: "Visitor1")
    client = CollectionTestData::FakeCollectionClient.new(
      comment_pages: { "m-1" => [ CollectionTestData.paged([ owner_item, visitor_item ]) ] }
    )

    result = run_scan(client, bot_on: true)

    assert_equal 2, result.new_comments
    assert_equal "owner", InstagramComment.find_by!(instagram_comment_id: "c-owner").author_kind
    assert_equal "visitor", InstagramComment.find_by!(instagram_comment_id: "c-visitor").author_kind
    assert InstagramComment.find_by!(instagram_comment_id: "c-visitor").collected_with_bot_on?
  end

  test "최상위 댓글과 함께 오는 대댓글 묶음을 상위 댓글과 연결해 저장한다" do
    # F4 — replies.data 저장(과거 결함 회귀 방지)
    top = comment_item("c1", replies: [ CollectionTestData.reply_item(id: "r1") ])
    client = CollectionTestData::FakeCollectionClient.new(comment_pages: { "m-1" => [ CollectionTestData.paged([ top ]) ] })

    result = run_scan(client)

    assert_equal 2, result.new_comments
    reply = InstagramComment.find_by!(instagram_comment_id: "r1")
    assert reply.reply?
    assert_equal InstagramComment.find_by!(instagram_comment_id: "c1").id, reply.parent_id
    assert_equal "owner", reply.author_kind
  end

  test "잘린 대댓글 묶음은 GET replies로 이어 본다 — 상위는 그 최상위 댓글이다" do
    # F4 — 이어 보기
    top = comment_item("c1", replies: { data: [ CollectionTestData.reply_item(id: "r1") ], next_after: "rc1" })
    client = CollectionTestData::FakeCollectionClient.new(
      comment_pages: { "m-1" => [ CollectionTestData.paged([ top ]) ] },
      reply_pages: { "c1" => [ CollectionTestData.paged([ CollectionTestData.reply_item(id: "r2") ]) ] }
    )

    result = run_scan(client)

    assert_equal 3, result.new_comments
    assert_equal "c1", client.calls_for(:replies).first[:comment_id]
    assert_equal InstagramComment.find_by!(instagram_comment_id: "c1").id,
                 InstagramComment.find_by!(instagram_comment_id: "r2").parent_id
  end

  test "대댓글 이어 보기는 댓글당 5페이지·조회 1회당 10페이지를 넘지 않는다" do
    # COL-006 — 대댓글 상한(예외도 아님 — 조용히 건너뛴다)
    reply_pages = 7.times.map { |i| CollectionTestData.paged([ CollectionTestData.reply_item(id: "r#{i}") ], next_after: "rc#{i}") }
    top = comment_item("c1", replies: { data: [ CollectionTestData.reply_item(id: "r0") ], next_after: "rc1" })
    client = CollectionTestData::FakeCollectionClient.new(
      comment_pages: { "m-1" => [ CollectionTestData.paged([ top ]) ] },
      reply_pages: { "c1" => reply_pages }
    )

    run_scan(client, max_pages: 1)

    assert_equal 5, client.calls_for(:replies).size # 댓당 상한 5
    assert_equal 5, InstagramComment.where(parent_id: InstagramComment.find_by!(instagram_comment_id: "c1").id).count
  end

  test "대댓글 이어 보기가 댓글당 상한에 걸린 스레드는 상한 밖 대댓글을 삭제 표시하지 않는다" do
    # M1 회귀 — LRN-001·PRD 11.2: 못 본 것과 사라진 것은 다르다(예외 아님 — 조용히 건너뛴다)
    outside = CollectionTestData.create_comment!(post: @post, instagram_comment_id: "r-out", last_seen_at: 2.days.ago)
    parent = CollectionTestData.create_comment!(post: @post, instagram_comment_id: "c1", last_seen_at: nil)
    outside.update!(parent: parent) # 상한 밖에 밀려난 살아 있는 대댓글(이번 조회에 못 들어온다)
    reply_pages = 7.times.map { |i| CollectionTestData.paged([ CollectionTestData.reply_item(id: "r#{i}") ], next_after: "rc#{i + 1}") }
    top = comment_item("c1", replies: { data: [ CollectionTestData.reply_item(id: "r0") ], next_after: "rc1" })
    client = CollectionTestData::FakeCollectionClient.new(
      comment_pages: { "m-1" => [ CollectionTestData.paged([ top ]) ] },
      reply_pages: { "c1" => reply_pages }
    )

    result = run_scan(client, max_pages: 1)

    assert_equal "completed", result.outcome
    assert_equal 5, client.calls_for(:replies).size # 댓글당 상한 5
    assert_not outside.reload.deleted_on_instagram? # 상한으로 못 본 대댓글은 사라진 것이 아니다
  end

  test "끝까지 본 스레드는 이 조회에 보지 못한 대댓글만 삭제 표시하고 본 행은 그대로 둔다" do
    # M1 회귀 — LRN-001·PRD 11.2: 스레드 단위 삭제 판정
    parent = CollectionTestData.create_comment!(post: @post, instagram_comment_id: "c1", last_seen_at: nil)
    gone = CollectionTestData.create_comment!(post: @post, parent: parent, instagram_comment_id: "r-gone",
                                              last_seen_at: 2.days.ago)
    other_parent = CollectionTestData.create_comment!(post: @post, instagram_comment_id: "c2", last_seen_at: nil)
    untouched = CollectionTestData.create_comment!(post: @post, parent: other_parent, instagram_comment_id: "r-keep",
                                                   last_seen_at: 2.days.ago) # 이번 조회에 없는 다른 스레드
    top = comment_item("c1", replies: { data: [ CollectionTestData.reply_item(id: "r1") ], next_after: "rc1" })
    client = CollectionTestData::FakeCollectionClient.new(
      comment_pages: { "m-1" => [ CollectionTestData.paged([ top ]) ] },
      reply_pages: { "c1" => [ CollectionTestData.paged([ CollectionTestData.reply_item(id: "r2") ]) ] } # 다음 페이지 없음 — 끝까지 봄
    )

    run_scan(client, max_pages: 1)

    assert gone.reload.deleted_on_instagram? # 이어 보기로 끝까지 봤으니 못 본 행은 삭제 표시
    assert_not InstagramComment.find_by!(instagram_comment_id: "r2").deleted_on_instagram? # 이번에 본 행
    assert_not untouched.reload.deleted_on_instagram? # 상대 스레드는 아직 못 봤다
    assert_not parent.reload.deleted_on_instagram?
  end

  test "새로고침 완료 시 사라진 최상위 댓글과 그에 달린 대댓글을 함께 삭제 표시한다" do
    # M1 — F4 삭제 표시(사라진 댓글의 대댓글도 함께 사라진 것이다)
    parent = CollectionTestData.create_comment!(post: @post, instagram_comment_id: "c-gone", last_seen_at: 2.days.ago)
    gone_reply = CollectionTestData.create_comment!(post: @post, parent: parent, instagram_comment_id: "r-gone",
                                                    last_seen_at: 2.days.ago)
    item = comment_item("c1")
    client = CollectionTestData::FakeCollectionClient.new(comment_pages: { "m-1" => [ CollectionTestData.paged([ item ]) ] })

    run_scan(client, mode: :refresh)

    assert parent.reload.deleted_on_instagram?
    assert gone_reply.reload.deleted_on_instagram?
  end

  test "게시글당 최상위 댓글은 최대 5페이지이고 남은 커서를 저장해 다음에 이어 간다" do
    # COL-006 — 게시글 페이지 상한(capped)·이어 보기
    pages = 6.times.map { |i| CollectionTestData.paged([ comment_item("c#{i}") ], next_after: "cur#{i}") }
    client = CollectionTestData::FakeCollectionClient.new(comment_pages: { "m-1" => pages })

    result = run_scan(client, max_pages: 5)

    assert_equal "capped", result.outcome
    assert_equal 5, result.pages
    assert_equal "cur4", @post.reload.scan_cursor
    assert_equal 5, InstagramComment.where(instagram_post: @post).count

    resume = CollectionTestData::FakeCollectionClient.new(
      comment_pages: { "m-1" => [ CollectionTestData.paged([ comment_item("c5") ]) ] }
    )
    resumed = run_scan(resume, mode: :refresh, max_pages: 5)

    assert_equal "completed", resumed.outcome # 남은 1페이지를 보고 마친다
    assert_equal "cur4", resume.calls_for(:comments).first[:after] # 커서부터 이어 간다
    assert_equal 6, InstagramComment.where(instagram_post: @post).count
    assert_nil @post.reload.scan_cursor
  end

  test "마지막 페이지(다음 커서 없음)에서 첫 페이지를 반복 호출하지 않는다" do
    # COL-006 — 과거 결함 회귀 방지
    client = CollectionTestData::FakeCollectionClient.new(
      comment_pages: { "m-1" => [ CollectionTestData.paged([ comment_item("c1") ]) ] }
    )

    result = run_scan(client)

    assert_equal "completed", result.outcome
    assert_equal 1, client.calls_for(:comments).size
  end

  test "변경 조회는 새 행이 없는 페이지에서 멈추고 그 페이지의 대댓글 이어 보기는 하지 않는다" do
    # COL-007 — 변경 조회(정상)
    CollectionTestData.create_comment!(post: @post, instagram_comment_id: "c-old", commented_at: 2.days.ago)
    new_top = comment_item("c-new") # 새 댓글은 맨 앞
    old_item = comment_item("c-old", replies: { data: [], next_after: "rc9" }) # 멈출 페이지의 잘린 묶음
    client = CollectionTestData::FakeCollectionClient.new(
      comment_pages: { "m-1" => [ CollectionTestData.paged([ new_top ], next_after: "cur1"),
                                 CollectionTestData.paged([ old_item ]) ] }
    )

    result = run_scan(client, mode: :change, api_comments_count: 2)

    assert_equal "stopped", result.outcome
    assert_equal 1, result.new_comments
    assert_empty client.calls_for(:replies) # 멈춘 페이지의 이어 보기 없음
    assert_equal 2, @post.reload.comments_count # API 값으로 맞춘다
    assert_nil @post.scan_cursor
    old = InstagramComment.find_by!(instagram_comment_id: "c-old")
    assert_not old.deleted_on_instagram? # 멈춘 페이지의 스레드는 삭제 표시하지 않는다(M1 — 아직 못 본 것이다)
  end

  test "변경 조회가 끝까지 가면 comments_count를 API 값으로 맞춘다" do
    # COL-007 — 끝까지 간 경우
    client = CollectionTestData::FakeCollectionClient.new(
      comment_pages: { "m-1" => [ CollectionTestData.paged([ comment_item("c1") ]) ] }
    )

    result = run_scan(client, mode: :change, api_comments_count: 7)

    assert_equal "completed", result.outcome
    assert_equal 7, @post.reload.comments_count
  end

  test "새로고침 조회가 여러 주기에 걸쳐 마치면 comments_count를 비운다" do
    # COL-007 — 새로고침 완료 후 변경 조회 1회 유도
    pages = 2.times.map { |i| CollectionTestData.paged([ comment_item("c#{i}") ], next_after: "cur#{i}") }
    @post.update!(scan_cursor: "cur0", scan_started_at: 1.minute.ago) # 이어 보기 상태에서 시작
    client = CollectionTestData::FakeCollectionClient.new(comment_pages: { "m-1" => pages })

    result = run_scan(client, mode: :refresh, api_comments_count: 9)

    assert_equal "completed", result.outcome
    assert_nil @post.reload.comments_count
    assert_nil @post.scan_cursor
    assert_nil @post.scan_started_at
  end

  test "변경 조회가 상한으로 끝나면 다음 조회가 이어 보기로 마치고 댓글 수가 비워져 변경 조회 1회가 다시 일어난다" do
    # COL-007 — 커버리지 구멍: capped 변경 조회 → 새로고침 이어 보기 → 완료(comments_count 비움) → 변경 조회 재개
    pages = 6.times.map { |i| CollectionTestData.paged([ comment_item("c#{i}") ], next_after: "cur#{i}") }
    first = run_scan(CollectionTestData::FakeCollectionClient.new(comment_pages: { "m-1" => pages }),
                     mode: :change, api_comments_count: 99)
    assert_equal "capped", first.outcome
    assert_equal "cur4", @post.reload.scan_cursor
    assert_not @post.change_scan_due?(api_count: 99) # 커서가 남아 변경 조회 판정은 이어 보기에 양보한다

    resume = run_scan(CollectionTestData::FakeCollectionClient.new(
      comment_pages: { "m-1" => [ CollectionTestData.paged([ comment_item("c5") ]) ] }
    ), mode: :refresh, api_comments_count: 99)
    assert_equal "completed", resume.outcome
    assert_nil @post.reload.comments_count # 여러 주기에 걸친 새로고침 완료 — 다음 주기 변경 조회 1회 유도
    assert_nil @post.scan_cursor

    assert @post.change_scan_due?(api_count: 99) # 저장값이 비어 있어 변경 조회 1회가 다시 일어난다
  end

  test "저장 경합 — 다른 실행이 먼저 저장한 댓글은 유니크 제약을 갱신 경로로 흡수한다" do
    # M2 · COL-002 — find_by가 nil을 돌려 create!가 RecordNotUnique를 내도 행 1개로 마친다
    existing = CollectionTestData.create_comment!(post: @post, instagram_comment_id: "c1", last_seen_at: 1.hour.ago)
    item = comment_item("c1") # 이미 저장된 댓글 — 유니크 인덱스가 실제로 예외를 낸다
    client = CollectionTestData::FakeCollectionClient.new(comment_pages: { "m-1" => [ CollectionTestData.paged([ item ]) ] })

    original = InstagramComment.method(:find_by)
    first_find = true
    InstagramComment.define_singleton_method(:find_by) do |*args, **kwargs, &block|
      if first_find
        first_find = false
        nil # 첫 조회만 nil — 다른 실행이 이미 저장한 행을 못 본 것처럼 만든다
      else
        original.call(*args, **kwargs, &block) # 원래 메서드(클래스 수신자)로 되돌려 준다
      end
    end
    begin
      result = run_scan(client)
    ensure
      InstagramComment.define_singleton_method(:find_by, original)
    end

    assert_equal 1, InstagramComment.where(instagram_post: @post).count
    assert_equal "completed", result.outcome
    assert_equal 0, result.new_comments # 중복 생성 대신 갱신 경로로 갔다
  end

  test "새로고침 완료 시 마지막 시작 뒤 보지 못한 댓글만 삭제 표시한다" do
    # F4 — 삭제 표시(행은 보존)
    gone = CollectionTestData.create_comment!(post: @post, instagram_comment_id: "c-gone", last_seen_at: 2.days.ago)
    seen = CollectionTestData.create_comment!(post: @post, instagram_comment_id: "c-seen", last_seen_at: nil)
    item = CollectionTestData.comment_item(id: "c-seen")
    client = CollectionTestData::FakeCollectionClient.new(comment_pages: { "m-1" => [ CollectionTestData.paged([ item ]) ] })

    run_scan(client, mode: :refresh)

    assert gone.reload.deleted_on_instagram?
    assert_not seen.reload.deleted_on_instagram?
  end

  test "한 게시글의 일시 오류는 그 게시글만 실패로 기록하고 실패 페이지의 커서를 남긴다" do
    # COL-008 — 예외(1페이지 성공 뒤 2페이지에서 일시 오류)
    pages = [ CollectionTestData.paged([ comment_item("c1") ], next_after: "cur1"),
              CollectionTestData.paged([ comment_item("c2") ]) ]
    client = second_call_failing_client(pages, Instagram::TransientError.new("일시 오류"))

    result = run_scan(client)

    assert_equal "failed", result.outcome
    assert_equal 2, result.pages # 1페이지 성공 + 실패한 1페이지 시도
    assert_equal 1, InstagramComment.where(instagram_post: @post).count # 성공한 1페이지만 저장
    assert_equal "transient", @post.reload.scan_error_code
    assert_equal "cur1", @post.scan_cursor # 다음 조회가 실패 페이지부터 이어 본다
  end

  test "미분류 오류는 1시간 뒤에 다시 시도한다" do
    # COL-008 — 경계(1시간)
    client = CollectionTestData::FakeCollectionClient.new(
      fail_on: [ [ :comments, Instagram::ApiError.new("미분류", code: 100) ] ]
    )

    result = run_scan(client)

    assert_equal "failed", result.outcome
    assert_equal "100", @post.reload.scan_error_code
    assert_not @post.scan_retryable?(at: Time.current)
    assert_not @post.scan_retryable?(at: 59.minutes.from_now)
    assert @post.scan_retryable?(at: 1.hour.from_now)
  end

  test "조회 중 토큰 무효·계정 제한은 연결 오류 기록과 봇 정지로 이어진다" do
    # ACC-005·RPL-010 — 예외
    enable_bot!
    client = CollectionTestData::FakeCollectionClient.new(
      fail_on: [ [ :comments, Instagram::AccountRestrictedError.new("계정 제한", code: 368) ] ]
    )

    assert_raises(CommentCollections::ConnectionBroken) { run_scan(client) }

    assert_equal "error", @connection.reload.status
    assert_not BotSetting.current.enabled?
  end
end
