# frozen_string_literal: true

module ReciprocalVisits
  # 답방 도우미 계정 목록 조회(9.6) — 최근 30일(수집 대상 기준과 정합, COL-003·DSH-001)에
  # 최상위 댓글을 단 방문자 계정을 username별로 묶고, 답방 완료 기록과 비교해 대기/완료를 판정한다.
  # 대기 = 기록 없음 또는 완료 시각 < 마지막 댓글 시각(완료 후 새 댓글이면 자동 재대기).
  # 외부 API 호출이 전혀 없다(PRD 12.6).
  class AccountsQuery
    RecentComment = Struct.new(:at, :text, :post_caption, keyword_init: true)
    Row = Struct.new(:username, :last_commented_at, :comments_count, :last_comment_text,
                     :post_caption, :post_permalink, :status, :reciprocated_at, :recent_comments,
                     keyword_init: true)
    Result = Struct.new(:rows, :pending_count, keyword_init: true)

    WINDOW = 30.days

    def initialize(now: Time.current)
      @since = now - WINDOW
    end

    def call
      visits = ReciprocalVisit.all.index_by(&:username)
      rows = grouped_comments.filter_map { |username, comments| build_row(username, comments, visits[username]) }
      # 9.6 + 사용자 요청: 대기 먼저, 대기 중은 마지막 댓글 오름차순(오래된 댓글부터 — 가장 밀린 계정부터 처리),
      # 완료는 내림차순 유지.
      pending, done = rows.partition { |row| row.status == :pending }
      pending.sort_by! { |row| row.last_commented_at }
      done.sort_by! { |row| -row.last_commented_at.to_i }
      rows.replace(pending + done)

      Result.new(rows: rows, pending_count: rows.count { |row| row.status == :pending })
    end

    private

    # 운영자 댓글은 코드로 방어해 제외한다(최상위 댓글도 author_kind가 owner일 수 있다).
    def grouped_comments
      InstagramComment.top_level
                      .where.not(author_kind: "owner")
                      .where.not(username: [ nil, "" ])
                      .visible
                      .where(created_at: @since..)
                      .includes(:instagram_post)
                      .order(:created_at, :id)
                      .group_by(&:username)
    end

    def build_row(username, comments, visit)
      last = comments.last
      post = last.instagram_post
      done = visit && visit.reciprocated_at >= last.created_at

      Row.new(
        username: username,
        last_commented_at: last.created_at,
        comments_count: comments.size,
        last_comment_text: last.text,
        post_caption: post&.caption,
        post_permalink: post&.permalink,
        status: done ? :done : :pending,
        reciprocated_at: visit&.reciprocated_at,
        recent_comments: comments.reverse.map { |comment|
          RecentComment.new(at: comment.created_at, text: comment.text,
                            post_caption: comment.instagram_post&.caption)
        }
      )
    end
  end
end
