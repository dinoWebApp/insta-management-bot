# frozen_string_literal: true

# 학습 예시 만들기 — F3. 최근 게시글(LRN-009)의 댓글을 수집 도메인 공개 진입점으로 새로고침한 뒤
# DB에서 "방문자 최상위 댓글 → 계정주인 대댓글" 쌍을 추출해 tone_examples를 통째로 다시 만든다(LRN-001·002).
class ToneLearnings::BuildExamplesService
  Result = Struct.new(:post_count, :example_count, keyword_init: true)

  def initialize(connection:, client: nil, state: CollectionState.current, now: Time.current)
    @connection = connection
    @client = client
    @state = state
    @now = now
  end

  def call(bot_on: false)
    client = @client || Instagram::Client.new(access_token: @connection.access_token)

    # 학습 데이터 수집은 댓글 수집(F4)의 공개 진입점을 재사용한다(PRD F3 구현 방식).
    sync = CommentCollections::SyncRecentPostsService.new(
      connection: @connection, client: client, state: @state, now: @now
    ).call(post_limit: ToneLearnings::LEARNING_POST_LIMIT, bot_on: bot_on)

    example_count = rebuild_examples!(post_ids: sync.post_ids)
    Result.new(post_count: sync.post_count, example_count: example_count)
  end

  private

  # 쌍을 통째로 다시 만든다(한 트랜잭션). 계정주인 대댓글 1건이 1쌍이다.
  # 봇 답글은 author_kind = 'bot' 행이므로 어떤 경우에도 제외된다(LRN-002).
  def rebuild_examples!(post_ids:)
    ToneExample.transaction do
      ToneExample.delete_all
      ToneExample.insert_all!(pair_rows(post_ids: post_ids)) if post_ids.present?
      ToneExample.count
    end
  end

  # 하나의 SQL로 쌍을 뽑는다 — 대댓글(계정주인, 삭제 아님, 본문 있음)과 그 상위 댓글(방문자·최상위,
  # 삭제 아님, 본문 있음)을 이번 학습 범위 게시글로 한정한다(LRN-001·009).
  def pair_rows(post_ids:)
    replies = InstagramComment
              .joins("INNER JOIN instagram_comments AS parent_comments " \
                     "ON parent_comments.id = instagram_comments.parent_id")
              .where(
                instagram_comments: {
                  author_kind: "owner", deleted_on_instagram: false, instagram_post_id: post_ids
                },
                parent_comments: {
                  parent_id: nil, author_kind: "visitor", deleted_on_instagram: false
                }
              )
              .where.not(instagram_comments: { text: [ nil, "" ] })
              .where.not(parent_comments: { text: [ nil, "" ] })
              .where.not(instagram_comments: { commented_at: nil }) # 작성 시각 없는 대댓글은 쌍에서 뺀다 — NOT NULL(replied_at) 위반으로 학습 전체가 실패하지 않게
              .select(
                "instagram_comments.id AS source_comment_id",
                "instagram_comments.commented_at AS replied_at",
                "parent_comments.text AS comment_text",
                "instagram_comments.text AS reply_text"
              )

    replies.map do |row|
      attrs = row.attributes
      {
        source_comment_id: attrs["source_comment_id"],
        comment_text: attrs["comment_text"],
        reply_text: attrs["reply_text"],
        replied_at: attrs["replied_at"],
        created_at: @now,
        updated_at: @now
      }
    end
  end
end
