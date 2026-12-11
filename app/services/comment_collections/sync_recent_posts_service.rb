# frozen_string_literal: true

# 학습 데이터 수집용 공개 진입점 — F4. 다른 도메인(말투 학습)은 이 서비스를 호출하고
# 수집 내부 서비스를 직접 부르지 않는다(ARCHITECTURE_CONVENTION — 타 도메인은 공개 진입점으로만).
# 대상 게시글 고르기·모드 판정은 COL-007(변경 조회·새로고침 조회)을 따른다.
class CommentCollections::SyncRecentPostsService
  Result = Struct.new(:post_count, :scanned_posts, :failed_posts, :comment_pages, :new_comments,
                      :post_ids, :busy_posts, keyword_init: true)
  # post_ids — 이번 동기화의 게시글 행 ID 목록. 말투 학습이 학습 범위(최근 게시글)를 식별해
  # 쌍 추출 범위를 한정하는 데 쓴다(LRN-009).
  # busy_posts — 수집 잠금을 얻지 못해(수집 주기가 돼 있어) 건너뛴 게시글 수.

  def initialize(connection:, client:, state: CollectionState.current, now: Time.current)
    @connection = connection
    @client = client
    @state = state
    @now = now
  end

  def call(post_limit:, bot_on: false)
    raise CommentCollections::Paused if @state.paused?(at: @now) # COL-004 — 멈춤 중이면 호출하지 않는다

    entries = CommentCollections::SyncPostsService.new(
      connection: @connection, client: @client, state: @state,
      limit: post_limit, max_pages: 1
    ).call

    scanned = 0
    failed = 0
    busy = 0
    comment_pages = 0
    new_comments = 0

    entries.each do |entry|
      next unless entry.post.scan_retryable?(at: @now) # 1시간 안에 실패한 비일시 오류는 건너뛴다(COL-008)

      mode = pick_mode(entry)
      next if mode.nil? # 댓글 수가 안 바뀌고 새로고침이 필요 없는 게시글(COL-007)

      result = with_collection_lock do
        CommentCollections::ScanPostService.new(
          client: @client, connection: @connection, state: @state, now: @now
        ).call(
          post: entry.post, mode: mode, api_comments_count: entry.api_comments_count,
          max_pages: CommentCollections::MAX_COMMENT_PAGES_PER_CYCLE, bot_on: bot_on
        ) # Paused·ConnectionBroken은 그대로 전파한다(잠금은 ensure에서 풀린다)
      end
      unless result
        busy += 1 # 수집 주기가 돼 있어 이번 차례에 건너뛴 게시글(COL-002·COL-009)
        next
      end

      scanned += 1
      failed += 1 if result.outcome == "failed"
      comment_pages += result.pages
      new_comments += result.new_comments
    end

    Result.new(
      post_count: entries.size, scanned_posts: scanned, failed_posts: failed,
      comment_pages: comment_pages, new_comments: new_comments, busy_posts: busy,
      post_ids: entries.map { |entry| entry.post.id } # LRN-009 — 학습 범위 한정용
    )
  rescue Instagram::Error => e
    raise e unless CommentCollections.cycle_wide_error?(e)

    CommentCollections.handle_instagram_error(e, connection: @connection, state: @state)
  end

  private

  # 수집 주기와 같은 잠금 — 학습과 수집 주기가 같은 게시글을 동시에 스캔하지 않게 한다(COL-002·COL-009).
  # 게시글 하나를 조회하는 동안만 쥔다 — 오래 쥐면 3분 takeover 규칙과 부딪힌다.
  # 잠금을 얻지 못하면(수집 주기가 돼 있으면) 그 게시글은 이번 차례에 건너뛴다 → false.
  def with_collection_lock
    # 잠금 시각은 실제 시계로 찍는다 — 학습이 3분 넘게 돌아도 시작 시각(@now)이 노화해
    # 뒤쪽 게시글의 잠금이 수집 주기의 takeover(3분) 대상이 되지 않게 한다.
    locked_at = Time.current
    return false unless @state.acquire_lock!(at: locked_at)

    begin
      yield # Paused·ConnectionBroken은 그대로 전파한다 — 잠금은 ensure에서 풀린다
    ensure
      @state.release_lock!(locked_at: locked_at) # 내가 찍은 잠금만 놓는다
    end
  end

  # 변경 조회 우선 — 댓글 수가 바뀌면 :change, 아니면 새로고침이 필요할 때 :refresh(COL-007).
  def pick_mode(entry)
    if entry.post.change_scan_due?(api_count: entry.api_comments_count)
      :change
    elsif entry.post.refresh_due?(at: @now)
      :refresh
    end
  end
end
