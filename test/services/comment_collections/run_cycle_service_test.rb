# frozen_string_literal: true

require "test_helper"

class CommentCollections::RunCycleServiceTest < ActiveSupport::TestCase
  setup do
    travel_to Time.current
    @state = CollectionState.current
    @connection = create_connection!
  end

  teardown do
    travel_back
    WebMock.reset!
  end

  def run_cycle(client, connection: @connection, now: Time.current)
    CommentCollections::RunCycleService.new(
      connection: connection, client: client, state: @state,
      setting: BotSetting.current, now: now
    ).call
  end

  def cycle_media(item)
    CollectionTestData::FakeCollectionClient.new(media_pages: [ CollectionTestData.paged([ item ]) ])
  end

  test "봇이 꺼져 있어도 주기가 돌고 댓글을 수집한다 — 꺼짐 기록은 false다" do
    # COL-001 · GEN-001 — 정상
    item = CollectionTestData.media_item(id: "m-1", comments_count: 1)
    client = CollectionTestData::FakeCollectionClient.new(
      media_pages: [ CollectionTestData.paged([ item ]) ],
      comment_pages: { "m-1" => [ CollectionTestData.paged([ CollectionTestData.comment_item(id: "c1") ]) ] }
    )

    result = run_cycle(client)

    assert_equal "ran", result.outcome
    assert_equal 1, result.scanned_posts
    assert_equal 1, result.new_comments
    assert_not BotSetting.current.enabled?
    assert InstagramComment.find_by!(instagram_comment_id: "c1").collected_with_bot_on == false
    assert_equal Time.current, @state.reload.last_success_at
    assert_nil @state.locked_at # 주기가 어떤 결과로 끝나도 잠금은 풀린다
    assert_equal 12, @connection.reload.api_usage_percent # 호출 사용량 기록
  end

  test "봇이 켜져 있으면 수집 행에 켜짐을 기록한다" do
    # COL-001 — 켜짐
    enable_bot!
    item = CollectionTestData.media_item(id: "m-1", comments_count: 1)
    client = CollectionTestData::FakeCollectionClient.new(
      media_pages: [ CollectionTestData.paged([ item ]) ],
      comment_pages: { "m-1" => [ CollectionTestData.paged([ CollectionTestData.comment_item(id: "c1") ]) ] }
    )

    run_cycle(client)

    assert InstagramComment.find_by!(instagram_comment_id: "c1").collected_with_bot_on?
  end

  test "연결이 없으면 no_connection으로 건너뛰고 API를 호출하지 않는다" do
    # 시작 가드 1 — 정상(스킵)
    client = CollectionTestData::FakeCollectionClient.new

    result = run_cycle(client, connection: nil) # 연결 행을 만들지 않은 상태

    assert_equal "skipped", result.outcome
    assert_equal "no_connection", result.reason
    assert_empty client.calls
  end

  test "연결이 오류면 connection_error로 건너뛰고 API를 호출하지 않는다" do
    # 시작 가드 2 — ACC-005
    client = CollectionTestData::FakeCollectionClient.new

    @connection.update!(status: "error", last_error_code: "190")
    result = run_cycle(client)

    assert_equal "skipped", result.outcome
    assert_equal "connection_error", result.reason
    assert_empty client.calls
  end

  test "멈춤 복구 시각이 미래면 paused로 건너뛰고 API를 호출하지 않는다" do
    # 시작 가드 3 — COL-004
    @state.pause_for_rate_limit!(regain_access_in: 7, at: Time.current)
    client = CollectionTestData::FakeCollectionClient.new

    result = run_cycle(client)

    assert_equal "skipped", result.outcome
    assert_equal "paused", result.reason
    assert_empty client.calls
  end

  test "복구 시각이 지났으면 멈춤을 풀고 주기를 진행한다" do
    # COL-004 — 복구
    @state.pause_for_rate_limit!(regain_access_in: 7, at: Time.current)
    item = CollectionTestData.media_item(id: "m-1", comments_count: 0)
    client = cycle_media(item)

    result = run_cycle(client, now: 7.minutes.from_now)

    assert_equal "ran", result.outcome
    assert_nil @state.reload.paused_until
    assert_nil @state.pause_reason
  end

  test "주기가 되지 않았으면 not_due로 건너뛴다 — 5초 여유 경계" do
    # 시작 가드 4 — 경계
    @state.record_attempt!(at: Time.current)
    client = CollectionTestData::FakeCollectionClient.new

    assert_equal "not_due", run_cycle(client, now: 54.seconds.from_now).reason # 주기 1분 − 여유 5초 전
    assert_equal "ran", run_cycle(client, now: 55.seconds.from_now).outcome # 여유 경계 지남 — 실행
  end

  test "다른 주기가 3분 안에 실행 중이면 locked로 건너뛰고, 3분 넘은 잠금은 가져간다" do
    # 시작 가드 5 — 경계(3분)
    @state.acquire_lock!(at: Time.current)
    item = CollectionTestData.media_item(id: "m-1", comments_count: 0)
    client = cycle_media(item)

    locked = run_cycle(client, now: 1.minute.from_now)
    assert_equal "locked", locked.reason
    assert_equal Time.current, @state.reload.locked_at # 건너뛴 주기는 남의 잠금을 지우지 않는다(MINOR 1)

    resumed = run_cycle(client, now: 3.minutes.from_now)
    assert_equal "ran", resumed.outcome # 끊긴 잠금으로 보고 가져간다
    assert_nil @state.reload.locked_at # 자기가 찍은 시각의 잠금만 놓는다
  end

  test "주기당 댓글 조회 합계 50페이지를 넘기면 남은 게시글은 다음 주기로 미룬다" do
    # COL-006 — 주기 상한
    items = 11.times.map { |i| CollectionTestData.media_item(id: "m-#{i}", comments_count: 99, timestamp: (12 - i).days.ago) }
    comment_pages = items.to_h { |item|
      [ item["id"], 5.times.map { |i|
        CollectionTestData.paged([ CollectionTestData.comment_item(id: "#{item['id']}-c#{i}") ], next_after: "cur#{i}")
      } ]
    }
    client = CollectionTestData::FakeCollectionClient.new(
      media_pages: [ CollectionTestData.paged(items) ], comment_pages: comment_pages
    )

    result = run_cycle(client)

    assert_equal "ran", result.outcome
    assert_equal 50, result.pages # 10개 게시글 × 5페이지
    assert_equal 10, result.scanned_posts
    assert_equal 0, client.calls_for(:comments).count { |call| call[:media_id] == "m-10" } # 11번째는 다음 주기로 미룬다
  end

  test "댓글 수가 안 바뀌고 새로고침을 마친 게시글은 조회하지 않는다" do
    # COL-007 — 정상(스킵)
    settled = CollectionTestData.create_post!(instagram_media_id: "m-settled", comments_count: 3, scanned_at: 30.minutes.ago)
    item = CollectionTestData.media_item(id: "m-settled", comments_count: 3, timestamp: 5.days.ago)
    client = cycle_media(item)

    result = run_cycle(client)

    assert_equal "ran", result.outcome
    assert_equal 0, result.scanned_posts
    assert_empty client.calls_for(:comments)
    assert_equal 30.minutes.ago, settled.reload.scanned_at
  end

  test "커서가 남은 게시글은 댓글 수가 같아도 계속 조회한다" do
    # COL-007 — 커서 우선
    capped = CollectionTestData.create_post!(instagram_media_id: "m-cap", comments_count: 3,
                                             scanned_at: 30.minutes.ago, scan_cursor: "cur4")
    item = CollectionTestData.media_item(id: "m-cap", comments_count: 3, timestamp: 5.days.ago)
    client = CollectionTestData::FakeCollectionClient.new(
      media_pages: [ CollectionTestData.paged([ item ]) ],
      comment_pages: { "m-cap" => [ CollectionTestData.paged([ CollectionTestData.comment_item(id: "c1") ]) ] }
    )

    result = run_cycle(client)

    assert_equal 1, result.scanned_posts
    assert_equal "cur4", client.calls_for(:comments).first[:after] # 커서부터 이어 간다
    assert_equal capped.id, InstagramComment.first.instagram_post_id
  end

  test "게시글 하나의 일시 오류는 그 게시글만 건너뛰고 나머지는 계속 수집한다" do
    # COL-008 — 정상(부분 실패)
    broken = CollectionTestData.media_item(id: "m-broken", comments_count: 1, timestamp: 5.days.ago)
    fine = CollectionTestData.media_item(id: "m-fine", comments_count: 1, timestamp: 6.days.ago)
    client = CollectionTestData::FakeCollectionClient.new(
      media_pages: [ CollectionTestData.paged([ broken, fine ]) ],
      comment_pages: { "m-fine" => [ CollectionTestData.paged([ CollectionTestData.comment_item(id: "c1") ]) ] },
      fail_on: [ [ :comments, Instagram::TransientError.new("일시 오류") ] ]
    )

    result = run_cycle(client)

    assert_equal "ran", result.outcome
    assert_equal 2, result.scanned_posts
    assert_equal 1, result.failed_posts
    assert_equal 1, result.new_comments
    assert_equal "transient", InstagramPost.find_by!(instagram_media_id: "m-broken").scan_error_code
  end

  test "게시글 하나의 재시도 — 일시 오류는 다음 주기에, 미분류 오류는 1시간 뒤에 다시 본다" do
    # COL-008 — 재시도 판정
    CollectionTestData.create_post!(instagram_media_id: "m-blocked", comments_count: 3,
                                    scan_error_code: "100", scan_failed_at: Time.current)
    transient = CollectionTestData.create_post!(instagram_media_id: "m-transient", comments_count: 3,
                                                scan_error_code: "transient", scan_failed_at: Time.current)
    item1 = CollectionTestData.media_item(id: "m-blocked", comments_count: 3, timestamp: 5.days.ago)
    item2 = CollectionTestData.media_item(id: "m-transient", comments_count: 3, timestamp: 6.days.ago)
    client = CollectionTestData::FakeCollectionClient.new(
      media_pages: [ CollectionTestData.paged([ item1, item2 ]) ],
      comment_pages: { "m-transient" => [ CollectionTestData.paged([]) ] }
    )

    result = run_cycle(client)

    assert_equal 1, result.scanned_posts # 일시 오류 게시글만 다시 조회
    assert client.calls_for(:comments).none? { |call| call[:media_id] == "m-blocked" }
  end

  test "게시글 목록의 일시 오류는 주기 실패 1회로 세고 3회 연속이면 15분 멈춘다" do
    # COL-009 — 경계(3회)
    item = CollectionTestData.media_item(id: "m-1", comments_count: 0)

    2.times do |i|
      client = CollectionTestData::FakeCollectionClient.new(
        media_pages: [ CollectionTestData.paged([ item ]) ],
        fail_on: [ [ :media_list, Instagram::TransientError.new("일시 오류") ] ]
      )
      result = run_cycle(client, now: i.minutes.from_now)
      assert_equal "failed", result.outcome
      assert_equal false, result.failure_pause
    end

    client = CollectionTestData::FakeCollectionClient.new(
      media_pages: [ CollectionTestData.paged([ item ]) ],
      fail_on: [ [ :media_list, Instagram::TransientError.new("일시 오류") ] ]
    )
    result = run_cycle(client, now: 2.minutes.from_now)

    assert_equal "failed", result.outcome
    assert result.failure_pause # 3회째 — 멈춤
    assert_equal 2.minutes.from_now + 15.minutes, @state.reload.paused_until # 3회째 시각(2분 뒤에 고정) + 15분
    assert_equal "connection_error", @state.pause_reason
  end

  test "주기가 성공하면 연속 실패 수는 0이 된다" do
    # COL-009 — 회복
    @state.record_failure!(code: 1, message: "x", at: Time.current)
    @state.record_failure!(code: 1, message: "x", at: Time.current)
    client = cycle_media(CollectionTestData.media_item(id: "m-1", comments_count: 0))

    result = run_cycle(client)

    assert_equal "ran", result.outcome
    assert_equal 0, @state.reload.consecutive_failures
  end

  test "주기 중 호출 한도 초과는 멈춤으로 끝내고 잡 재시도 대상이 아니다" do
    # COL-004 — 예외
    client = CollectionTestData::FakeCollectionClient.new(
      fail_on: [ [ :media_list, Instagram::RateLimitError.new("한도 초과", code: 4, regain_access_in: 7) ] ]
    )

    result = run_cycle(client)

    assert_equal "paused", result.outcome
    assert_equal "rate_limited", result.reason
    assert_equal 7.minutes.from_now, @state.reload.paused_until
    assert_nil @state.locked_at
  end

  test "주기 중 토큰 무효는 연결을 error로 바꾸고 봇을 멈춘다" do
    # ACC-005·RPL-010 — 예외
    enable_bot!
    client = CollectionTestData::FakeCollectionClient.new(
      fail_on: [ [ :media_list, Instagram::InvalidTokenError.new("토큰 만료", code: 190) ] ]
    )

    result = run_cycle(client)

    assert_equal "broken", result.outcome
    assert_equal "error", InstagramConnection.current.reload.status
    assert_not BotSetting.current.enabled?
    assert_nil @state.locked_at
  end

  test "주기 시작 뒤 토큰이 교체됐으면 연결을 끊지 않는다" do
    # ACC-007 — 예외(메모리의 연결 행은 시작 시점 값, DB는 교체된 값)
    stale = InstagramConnection.find(@connection.id) # 서비스에 넘길 시작 시점 값
    InstagramConnection.where(id: stale.id).update_all(token_issued_at: 1.minute.ago) # rubocop:disable Rails/SkipsModelValidations
    enable_bot!
    client = CollectionTestData::FakeCollectionClient.new(
      fail_on: [ [ :media_list, Instagram::InvalidTokenError.new("토큰 만료", code: 190) ] ]
    )

    result = run_cycle(client, connection: stale)

    assert_equal "broken", result.outcome
    assert_equal "active", stale.reload.status
    assert BotSetting.current.enabled?
  end
end
