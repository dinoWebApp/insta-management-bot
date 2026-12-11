# frozen_string_literal: true

# 게시글 목록 동기화 — F4(PRD 11.2). 인스타그램 게시글 ID로 유일 저장(COL-002)하고
# comments_count·조회 상태 열은 건드리지 않는다 — comments_count는 '마지막으로 댓글 조회를
# 마쳤을 때의 값'(변경 감지 기준선)이라 목록 값으로 덮으면 COL-007 판정이 틀어진다.
class CommentCollections::SyncPostsService
  def initialize(connection:, client:, state: CollectionState.current, posted_since: nil,
                 limit: CommentCollections::MEDIA_PAGE_SIZE, max_pages: CommentCollections::MAX_MEDIA_PAGES)
    @connection = connection
    @client = client
    @state = state
    @posted_since = posted_since
    @limit = limit
    @max_pages = max_pages
  end

  # → Array<CommentCollections::PostEntry> (최신순)
  def call
    entries = []
    after = nil

    @max_pages.times do
      response = @client.media_list(
        account_id: @connection.instagram_account_id,
        limit: @limit,
        after: after,
        since: since_param
      )
      data = response.is_a?(Hash) ? Array(response["data"]) : []
      entries.concat(save_items(data))

      # paging.next URL에는 토큰이 들어 있다 — 호출·저장·로그하지 않고 커서만 꺼낸다(SEC-004).
      paging = response.is_a?(Hash) ? response["paging"] : nil
      after = paging.is_a?(Hash) && paging["next"].present? ? paging.dig("cursors", "after") : nil
      break if after.blank?
    end

    entries
  rescue Instagram::Error => e
    raise e unless CommentCollections.cycle_wide_error?(e)

    CommentCollections.handle_instagram_error(e, connection: @connection, state: @state)
  end

  private

  # since는 대상 기간 시작 1일 전부터(PRD 10.1.1 — 경계 포함 여부 미확인으로 하루 여유, COL-003).
  def since_param
    return nil if @posted_since.nil?

    (@posted_since - CommentCollections::WINDOW_MARGIN).to_i
  end

  def save_items(data)
    data.filter_map do |item|
      media_id = item["id"].to_s
      next if media_id.blank? || item["timestamp"].blank?

      posted_at = Time.zone.parse(item["timestamp"])
      next if posted_at.nil?
      next if @posted_since.present? && posted_at < @posted_since
      next if item["media_product_type"].to_s.upcase == "STORY"

      post = upsert_post(item, media_id, posted_at)
      CommentCollections::PostEntry.new(post: post, api_comments_count: item["comments_count"]&.to_i)
    end
  end

  def upsert_post(item, media_id, posted_at)
    attributes = {
      instagram_account_id: @connection.instagram_account_id.to_s,
      permalink: item["permalink"],
      caption: item["caption"],
      media_type: item["media_type"],
      media_product_type: item["media_product_type"],
      posted_at: posted_at
    }
    post = InstagramPost.find_by(instagram_media_id: media_id)
    return update_post!(post, attributes) if post

    begin
      InstagramPost.create!(attributes.merge(instagram_media_id: media_id))
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
      # 다른 실행(학습·수집)이 같은 게시글을 먼저 저장했다 — 유니크 제약(DB 인덱스)이나 그 선행 검증이
      # 걸린 쪽은 갱신 경로로 보낸다(COL-002).
      update_post!(InstagramPost.find_by!(instagram_media_id: media_id), attributes)
    end
  end

  def update_post!(post, attributes)
    post.update!(attributes)
    post
  end
end
