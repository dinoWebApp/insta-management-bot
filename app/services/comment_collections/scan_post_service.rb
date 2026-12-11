# frozen_string_literal: true

# 게시글 하나의 댓글 조회 — F4(PRD 11.2). 게시글 하나의 실패는 그 게시글만 건너뛴다(COL-008),
# 주기 전체 오류(한도·연결 끊김)는 상위로 전파한다. 같은 댓글은 하나만 저장한다(COL-002) —
# 기존 행은 본문·좋아요·숨김·마지막 확인 시각만 갱신하고 작성자 구분·처음 수집 시각은 덮지 않는다(LRN-002).
class CommentCollections::ScanPostService
  Result = Struct.new(:outcome, :pages, :new_comments, keyword_init: true)
  # outcome: "completed"(끝 페이지까지 봄) / "stopped"(변경 조회가 새 행 없는 페이지에서 멈춤)
  #          / "capped"(페이지 상한 — 커서를 남김) / "failed"(게시글 하나의 오류 — COL-008)

  def initialize(client:, connection:, state: CollectionState.current, now: Time.current)
    @client = client
    @connection = connection
    @state = state
    @now = now
  end

  def call(post:, mode:, api_comments_count: nil,
           max_pages: CommentCollections::MAX_PAGES_PER_POST, bot_on: false)
    @post = post
    @mode = mode
    @api_comments_count = api_comments_count
    @bot_on = bot_on
    @pages = 0
    @top_pages = 0                      # 최상위 댓글 페이지 수 — max_pages(COL-006) 판정 기준
    @new_comments = 0
    @reply_pages = 0                    # 이 조회에서 지금까지 이어 본 대댓글 페이지 수
    @outcome = nil

    prepare_scan_start
    cursor = @continued ? @post.scan_cursor : nil
    while @outcome.nil? && @top_pages < max_pages
      cursor = fetch_page(after: cursor)
      break if cursor.blank? # 다음 페이지가 없으면 조회 끝 — 첫 페이지를 반복해 부르지 않는다
    end

    finish(outcome: @outcome || (cursor.present? ? "capped" : "completed"), cursor: cursor)
  rescue Instagram::Error => e
    handle_error(e, cursor: @current_cursor)
  end

  private

  # 시작 커서가 있으면(이어 보기) 기준 시각은 저장된 값, 없으면 지금 — 새로고침 시작 시각을
  # 저장해 둔다(완료 시 삭제 판정 기준).
  def prepare_scan_start
    @continued = @post.scan_cursor.present?
    if @continued
      @scan_started_at = @post.scan_started_at || @now
    else
      @scan_started_at = @now
      @post.update!(scan_started_at: @now)
    end
  end

  # 최상위 댓글 1페이지를 가져와 저장하고, 다음 페이지 커서를 돌려준다(없으면 nil).
  def fetch_page(after:)
    @current_cursor = after # 이 페이지를 가져올 때 쓴 커서 — 실패 시 이어 보기용(COL-008)
    @pages += 1
    @top_pages += 1
    response = @client.comments(media_id: @post.instagram_media_id,
                                limit: CommentCollections::COMMENT_PAGE_SIZE, after: after)
    data = response.is_a?(Hash) ? Array(response["data"]) : []
    new_rows = save_top_level_comments(data)

    # 변경 조회는 새 행이 없는 페이지에서 멈춘다 — 새 댓글은 최신순 맨 앞에 붙는다(PRD 11.2).
    @outcome = "stopped" if @mode == :change && new_rows.zero?

    reconcile_threads(data) unless @outcome == "stopped" # 멈췄으면 이어 보기 호출 없음(COL-007)
    next_cursor_from(response)
  end

  # 각 최상위 댓글의 대댓글 묶음을 마무리한다. 이어 보기까지 끝까지 본 스레드는 이 조회에서 보지 못한
  # 대댓글을 삭제된 것으로 표시한다. 상한에 걸려 끝까지 보지 못한 스레드는 표시하지 않는다 —
  # 못 본 것과 사라진 것은 다르다(PRD 11.2 · LRN-001).
  def reconcile_threads(data)
    data.each do |item|
      break if @reply_pages >= CommentCollections::MAX_REPLY_PAGES_PER_SCAN

      parent = find_comment_row(item)
      next if parent.nil?

      fully_read = fetch_thread_replies(item, parent)
      mark_unseen_replies_deleted(parent) if fully_read
    end
  end

  # 대댓글 이어 보기 — 묶음에 다음 페이지가 있으면 GET /{댓글ID}/replies로 이어 본다(댓글당 5페이지·조회 1회당 10페이지 상한).
  # 끝까지 봤으면 true, 상한에 걸렸으면 false를 돌려준다. 상한은 예외가 아니다.
  def fetch_thread_replies(item, parent)
    paging = replies_paging(item)
    return true if paging.blank? # 묶음이 잘리지 않았다 — 묶음으로 끝까지 본 것이다

    cursor = paging.dig("cursors", "after")
    started = @reply_pages
    while cursor.present? &&
          @reply_pages < CommentCollections::MAX_REPLY_PAGES_PER_SCAN &&
          @reply_pages < started + CommentCollections::MAX_REPLY_PAGES_PER_COMMENT
      cursor = fetch_reply_page(comment_id: item["id"].to_s, parent: parent, after: cursor)
    end
    cursor.blank?
  end

  # 이 스레드에서 이번 조회에 보지 못한 대댓글을 삭제된 것으로 표시한다(행은 보존).
  # 이번 조회에서 본 행은 last_seen_at에 @now가 찍혀 있어 걸리지 않는다.
  def mark_unseen_replies_deleted(parent)
    parent.replies.visible.where("last_seen_at < ?", @now)
          .update_all(deleted_on_instagram: true) # rubocop:disable Rails/SkipsModelValidations
  end

  def fetch_reply_page(comment_id:, parent:, after:)
    @pages += 1
    @reply_pages += 1
    response = @client.replies(comment_id: comment_id,
                               limit: CommentCollections::COMMENT_PAGE_SIZE, after: after)
    data = response.is_a?(Hash) ? Array(response["data"]) : []
    @new_comments += save_comments(data, parent: parent)
    next_cursor_from(response)
  end

  def next_cursor_from(response)
    paging = response.is_a?(Hash) ? response["paging"] : nil
    return nil unless paging.is_a?(Hash) && paging["next"].present? # URL은 읽지 않는다(SEC-004)

    paging.dig("cursors", "after")
  end

  def replies_paging(item)
    paging = item["replies"].is_a?(Hash) ? item["replies"]["paging"] : nil
    paging.is_a?(Hash) && paging["next"].present? ? paging : nil
  end

  def save_top_level_comments(data)
    saved = data.sum do |item|
      row, created = save_comment(item, parent: nil)
      next 0 if row.nil?

      # 최상위 댓글과 함께 오는 대댓글 묶음도 저장한다(계정주인 대댓글 대부분이 여기에 있다).
      replies = item["replies"].is_a?(Hash) && item["replies"]["data"].is_a?(Array) ? item["replies"]["data"] : []
      created + save_comments(replies, parent: row)
    end
    @new_comments += saved
    saved
  end

  # 대댓글 묶음 저장 — 상위 행은 이미 저장된 최상위 댓글 행을 쓴다.
  def save_comments(data, parent:)
    data.sum do |item|
      _row, created = save_comment(item, parent: parent)
      created
    end
  end

  # [행, 새로 만들었는가(1/0)] — 대댓글 저장에 상위 행이 필요하다.
  # 같은 댓글을 학습과 수집이 동시에 저장하는 경합에서는 유니크 제약이 걸린 쪽이 갱신 경로로 간다(COL-002).
  def save_comment(item, parent: nil)
    comment_id = item["id"].to_s
    return [ nil, 0 ] if comment_id.blank?

    existing = InstagramComment.find_by(instagram_comment_id: comment_id) # COL-002
    return [ update_comment!(existing, item), 0 ] if existing

    begin
      [ create_comment!(item, parent: parent, comment_id: comment_id), 1 ]
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
      # 다른 실행(학습·수집)이 같은 댓글을 먼저 저장했다 — 유니크 제약(DB 인덱스)이나 그 선행 검증이
      # 걸린 쪽은 같은 행을 갱신 경로로 보낸다(중복 행 없음, 예외 밖으로 나가지 않는다)(COL-002).
      [ update_comment!(InstagramComment.find_by!(instagram_comment_id: comment_id), item), 0 ]
    end
  end

  # 기존 행은 본문·좋아요·숨김·마지막 확인 시각만 갱신한다 —
  # author_kind·collected_with_bot_on·created_at·parent_id·username·commented_at은 덮지 않는다(LRN-002).
  def update_comment!(row, item)
    row.update!(
      text: item["text"],
      like_count: item["like_count"]&.to_i,
      hidden: item["hidden"] == true,
      last_seen_at: @now,
      deleted_on_instagram: false
    )
    row
  end

  def create_comment!(item, parent:, comment_id:)
    InstagramComment.create!(
      instagram_comment_id: comment_id,
      instagram_post: @post,
      parent: parent,
      username: item["username"],
      text: item["text"],
      commented_at: item["timestamp"].present? ? Time.zone.parse(item["timestamp"]) : nil,
      like_count: item["like_count"]&.to_i,
      hidden: item["hidden"] == true,
      last_seen_at: @now,
      created_at: @now,
      author_kind: InstagramComment.derive_author_kind(
        username: item["username"].to_s, owner_username: @connection.username
      ),
      collected_with_bot_on: @bot_on
    )
  end

  def find_comment_row(item)
    comment_id = item["id"].to_s
    return nil if comment_id.blank?

    InstagramComment.find_by(instagram_comment_id: comment_id)
  end

  # 조회 결과를 게시글에 저장한다.
  def finish(outcome:, cursor:)
    case outcome
    when "completed"
      mark_missing_comments_deleted
      # 여러 주기에 걸쳐 마쳤으면 댓글 수를 비워 다음 주기에 변경 조회 1회를 일으킨다(PRD 11.2).
      comments_count = @continued ? nil : (@api_comments_count || @post.comments_count)
      @post.update!(
        scanned_at: @now, scan_cursor: nil, scan_started_at: nil,
        scan_error_code: nil, scan_failed_at: nil, comments_count: comments_count
      )
    when "stopped"
      @post.update!(
        comments_count: @api_comments_count || @post.comments_count,
        scan_error_code: nil, scan_failed_at: nil
      ) # scanned_at·scan_started_at은 건드리지 않는다
    when "capped"
      @post.update!(scan_cursor: cursor, scan_error_code: nil, scan_failed_at: nil)
    end
    Result.new(outcome: outcome, pages: @pages, new_comments: @new_comments)
  end

  # 조회 완료 — 최상위 댓글은 모든 페이지를 봤으므로 마지막 새로고침 시작 뒤 보지 못한 행을 삭제 표시한다.
  # 사라진 댓글에 달린 대댓글도 함께 사라진 것이다(대댓글 단위 판정은 reconcile_threads가 이미 끝냈다).
  def mark_missing_comments_deleted
    gone_ids = @post.instagram_comments.visible.top_level.where("last_seen_at < ?", @scan_started_at).ids
    return if gone_ids.empty?

    InstagramComment.where(id: gone_ids).update_all(deleted_on_instagram: true) # rubocop:disable Rails/SkipsModelValidations
    InstagramComment.visible.where(parent_id: gone_ids).where("last_seen_at < ?", @scan_started_at)
                   .update_all(deleted_on_instagram: true) # rubocop:disable Rails/SkipsModelValidations
  end

  # 주기 전체 오류는 상위로 전파하고, 그 외(일시·미분류)는 이 게시글의 실패로 기록한다(COL-008).
  def handle_error(error, cursor:)
    if CommentCollections.cycle_wide_error?(error)
      CommentCollections.handle_instagram_error(error, connection: @connection, state: @state)
    end

    code =
      if error.is_a?(Instagram::TransientError)
        InstagramPost::TRANSIENT_ERROR_CODE
      elsif error.code.present?
        error.code.to_s
      else
        "unknown"
      end
    @post.record_scan_failure!(code: code, at: @now)
    @post.update!(scan_cursor: cursor) if cursor.present? # 다음 조회가 실패 페이지부터 이어 본다
    Result.new(outcome: "failed", pages: @pages, new_comments: @new_comments)
  end
end
