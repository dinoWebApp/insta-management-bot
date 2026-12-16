# frozen_string_literal: true

module CommentInboxes
  # 댓글함 목록 쿼리(F8·9.3) — 최상위 댓글 1행 단위(답글·게시글 포함), 필터·상태 탭·페이지네이션.
  # 상태 탭 7종은 8.5 표시 상태 조합으로 매핑한다:
  #   승인 대기=답글 pending · 발송 완료=posted · 보류=hold · 건너뜁=skip_reason 존재 ·
  #   실패=failed · 미처리=답글 행·skip 기록·계정주인 답변 모두 없음 · 전체=조건 없음
  class InboxQuery
    PER_PAGE = 50
    TABS = %w[all pending_approval posted hold skipped failed unprocessed].freeze

    # 한 행 = 최상위 댓글 + 게시글 + 그 댓글의 답글 행 전부(이력 포함) + 화면 표시 상태(8.5)
    Row = Struct.new(:comment, :post, :replies, :display_status, keyword_init: true)

    Result = Struct.new(:rows, :total_count, :tab_counts, :page, :has_next, keyword_init: true)

    def initialize(filters: {}, now: Time.current)
      @filters = filters.to_h.symbolize_keys.slice(:status, :period, :from, :to, :instagram_post_id, :q, :page)
      @now = now
    end

    def call
      scope = filtered_scope(status: current_status)
      total_count = scope.count
      comments = scope.newest_first.includes(:instagram_post).offset(offset).limit(PER_PAGE)
      rows = build_rows(comments)
      Result.new(
        rows: rows,
        total_count: total_count,
        tab_counts: tab_counts,
        page: page,
        has_next: offset + PER_PAGE < total_count
      )
    end

    # 필터가 적용된 상태 범위의 공개 진입점 — 일괄 승인(ApproveAllService)이 댓글 id 범위를 얻을 때 쓴다.
    # 필터 로직의 단일 정의 유지 — 서비스에서 조건을 재구현하지 않는다.
    def comments_for_status(status)
      filtered_scope(status: status)
    end

    private

    attr_reader :filters, :now

    def page
      value = filters[:page].to_i
      value.positive? ? value : 1
    end

    def offset
      (page - 1) * PER_PAGE
    end

    def current_status
      TABS.include?(filters[:status].to_s) ? filters[:status].to_s : "all"
    end

    # 상태 탭 건수(탭 라벨용) — 공통 필터를 같이 적용한다.
    def tab_counts
      TABS.index_with { |tab| filtered_scope(status: tab).count }
    end

    def filtered_scope(status:)
      scope = InstagramComment.top_level
      scope = scope.where(instagram_post_id: filters[:instagram_post_id]) if filters[:instagram_post_id].present?
      scope = apply_period(scope)
      scope = apply_search(scope)
      apply_status(scope, status)
    end

    # 기간 — created_at 기준, 한국 시간(Seoul) 하루 시작으로 계산한다(DSH-001).
    def apply_period(scope)
      case filters[:period]
      when "today"
        scope.where(created_at: now.beginning_of_day..)
      when "yesterday"
        scope.where(created_at: (now.beginning_of_day - 1.day)...now.beginning_of_day)
      when "week"
        scope.where(created_at: (now.beginning_of_day - 7.days)..)
      when "custom"
        from = parse_date(filters[:from])
        to = parse_date(filters[:to])
        if from && to
          scope.where(created_at: from.beginning_of_day..to.end_of_day)
        elsif from
          scope.where(created_at: from.beginning_of_day..)
        elsif to
          scope.where(created_at: ..to.end_of_day)
        else
          scope
        end
      else
        scope
      end
    end

    def parse_date(value)
      Date.parse(value.to_s)
    rescue ArgumentError, TypeError
      nil
    end

    # 검색 — 작성자 아이디·댓글 내용 부분 일치(9.3).
    def apply_search(scope)
      q = filters[:q].to_s.strip
      return scope if q.blank?

      like = "%#{InstagramComment.sanitize_sql_like(q)}%"
      scope.where("username LIKE :q OR text LIKE :q", q: like)
    end

    def apply_status(scope, status)
      case status
      when "pending_approval"
        # 계정주인이 직접 답한 댓글은 승인 대기 탭에서 제외한다(8.5·W3 — 행은 '계정주인이 답변'으로 전체 탭에 유지).
        scope.where(reply_status_exists(%w[pending])).where(<<~SQL.squish)
          NOT EXISTS (
            SELECT 1 FROM instagram_comments owner_replies
            WHERE owner_replies.parent_id = instagram_comments.id
              AND owner_replies.author_kind = 'owner'
          )
        SQL
      when "posted"
        scope.where(reply_status_exists(%w[posted]))
      when "hold"
        scope.where(reply_status_exists(%w[hold]))
      when "failed"
        scope.where(reply_status_exists(%w[failed]))
      when "skipped"
        scope.where(skip_reason_present)
      when "unprocessed"
        scope.where(no_reply_exists).where(skip_reason_present.not).where(<<~SQL.squish)
          NOT EXISTS (
            SELECT 1 FROM instagram_comments owner_replies
            WHERE owner_replies.parent_id = instagram_comments.id
              AND owner_replies.author_kind = 'owner'
          )
        SQL
      else
        scope
      end
    end

    def reply_status_exists(statuses)
      InstagramReply.where(status: statuses)
                    .where("instagram_replies.instagram_comment_id = instagram_comments.id")
                    .arel.exists
    end

    def no_reply_exists
      InstagramReply.where("instagram_replies.instagram_comment_id = instagram_comments.id").arel.exists.not
    end

    def skip_reason_present
      InstagramComment.arel_table[:skip_reason].not_eq(nil)
    end

    # 행 조립 — 답글·계정주인 대댓글은 쿼리 2회로 모아 eager load 효과를 낸다(뷰에서 쿼리 금지).
    def build_rows(comments)
      comment_ids = comments.map(&:id)
      replies_by_comment = InstagramReply.where(instagram_comment_id: comment_ids)
                                         .order(:id)
                                         .group_by(&:instagram_comment_id)
      owner_answered_ids = InstagramComment.where(parent_id: comment_ids, author_kind: "owner")
                                           .distinct
                                           .pluck(:parent_id)
      comments.map do |comment|
        replies = replies_by_comment[comment.id] || []
        Row.new(
          comment: comment,
          post: comment.instagram_post,
          replies: replies,
          display_status: display_status(comment, replies, owner_answered_ids)
        )
      end
    end

    # 8.5 표시 상태 — 우선순위: 계정주인 답변 > 답글 상태 > 건너뜁 > 미처리.
    def display_status(comment, replies, owner_answered_ids)
      return :owner_answered if owner_answered_ids.include?(comment.id)

      latest = replies.last
      return latest.status.to_sym if latest

      return :skipped if comment.skip_reason.present?

      :unprocessed
    end
  end
end
