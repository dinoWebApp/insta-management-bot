# frozen_string_literal: true

require "securerandom"

# 수집·학습 도메인 테스트용 데이터 헬퍼와 가짜 클라이언트(외부 API 호출 없음 — PRD 12.6).
# 모듈 함수라 테스트에서 CollectionTestData.create_post! 형태로 쓴다.
# 연결 행은 ConnectionTestData.create_connection!로 만든다(계정 ID·아이디가 서로 맞아야 한다).
module CollectionTestData
  # ConnectionTestData.create_connection!이 만드는 계정 아이디 — 이 아이디가 쓴 대댓글이 '계정주인'으로 구분된다.
  OWNER_USERNAME = "tester"
  # 가짜 paging.next URL에 넣는 표식 — 이 URL은 저장·로그에 남으면 안 된다(SEC-004).
  NEXT_URL_TOKEN_MARKER = "FAKE-NEXT-TOKEN-MARKER"

  module_function

  # 대상 계정 ID — 연결 테스트 데이터와 같은 계정.
  def account_id
    ConnectionTestData::ACCOUNT_ID
  end

  # 게시글 1행. 기본: 대상 계정의 1일 전 피드 게시글, 댓글 수 미확정(nil), 조회 이력 없음.
  def create_post!(**overrides)
    InstagramPost.create!({
      instagram_account_id: account_id,
      instagram_media_id: "media-#{next_number}-#{SecureRandom.hex(4)}",
      media_type: "IMAGE",
      media_product_type: "FEED",
      posted_at: 1.day.ago
    }.merge(overrides))
  end

  # 댓글 1행. 기본: 최상위 방문자 댓글, 1시간 전, 삭제되지 않은 행. parent를 주면 대댓글이다.
  def create_comment!(post: nil, parent: nil, **overrides)
    InstagramComment.create!({
      instagram_post: post || parent&.instagram_post,
      parent: parent,
      instagram_comment_id: "comment-#{next_number}-#{SecureRandom.hex(4)}",
      username: "visitor1",
      text: "방문자 댓글",
      commented_at: 1.hour.ago,
      author_kind: "visitor",
      collected_with_bot_on: false,
      deleted_on_instagram: false,
      last_seen_at: 1.hour.ago
    }.compact.merge(overrides))
  end

  # 계정주인 대댓글 1행 — 학습 예시의 재료가 되는 행.
  def create_owner_reply!(parent:, text: "감사합니다 😊", **overrides)
    create_comment!(parent: parent, username: OWNER_USERNAME, text: text, author_kind: "owner", **overrides)
  end

  # 학습 예시 1쌍을 통째로 만든다 — 방문자 최상위 댓글 + 계정주인 대댓글 + tone_examples 행.
  def create_example_pair!(post: nil, replied_at: 1.day.ago, comment_text: "좋아요!", reply_text: "감사합니다 😊")
    post ||= create_post!
    parent = create_comment!(post: post, username: "visitor1", text: comment_text, commented_at: replied_at - 1.minute)
    reply = create_owner_reply!(parent: parent, text: reply_text, commented_at: replied_at)
    ToneExample.create!(source_comment: reply, comment_text: comment_text, reply_text: reply_text, replied_at: replied_at)
  end

  # --- Instagram 응답 빌더(PRD 10.1.1 응답 형태) ---

  # 게시글 목록 응답의 항목 1건.
  def media_item(id:, comments_count: 0, timestamp: 1.day.ago, media_product_type: "FEED", media_type: "IMAGE")
    {
      "id" => id, "media_type" => media_type, "media_product_type" => media_product_type,
      "permalink" => "https://www.instagram.com/p/#{id}/", "caption" => "캡션",
      "timestamp" => timestamp.iso8601, "comments_count" => comments_count
    }
  end

  # 게시글 댓글 응답의 최상위 댓글 1건.
  # replies: 배열(다음 페이지 없는 대댓글 묶음) 또는 { data: [대댓글 항목, ...], next_after: "커서" }(잘린 묶음).
  def comment_item(id:, text: "댓글", username: "visitor1", timestamp: 1.hour.ago, replies: nil, hidden: false)
    item = {
      "id" => id, "text" => text, "username" => username,
      "timestamp" => timestamp.iso8601, "like_count" => 0, "hidden" => hidden
    }
    case replies
    when Hash then item["replies"] = paged(replies[:data] || [], next_after: replies[:next_after])
    when Array then item["replies"] = paged(replies)
    end
    item
  end

  # 대댓글 항목(GET /{댓글ID}/replies 응답과 같은 꼴). 기본 작성자는 계정주인.
  def reply_item(id:, text: "대댓글", username: OWNER_USERNAME, timestamp: 30.minutes.ago, hidden: false)
    {
      "id" => id, "text" => text, "username" => username,
      "timestamp" => timestamp.iso8601, "like_count" => 0, "hidden" => hidden
    }
  end

  # API 페이지 응답 1건. next_after를 주면 다음 페이지가 있다 — paging.next는 토큰이 든 URL이다(SEC-004).
  def paged(data, next_after: nil)
    return { "data" => data } if next_after.nil?

    {
      "data" => data,
      "paging" => {
        "cursors" => { "after" => next_after },
        "next" => "https://graph.facebook.com/v27.0/x?access_token=#{NEXT_URL_TOKEN_MARKER}&after=#{next_after}"
      }
    }
  end

  # --- 가짜 클라이언트(외부 호출 없음) ---

  # 가짜 Instagram 클라이언트 — 응답 대본을 들고 있다가 호출 순서대로 돌려준다. 수집 서비스에 client:로 주입한다.
  #   media_pages:   [게시글 목록 응답, ...] 호출 순서. 대본이 떨어지면 빈 페이지를 돌려준다.
  #   comment_pages: { 게시글 ID => [댓글 페이지 응답, ...] } 호출 순서.
  #   reply_pages:   { 댓글 ID => [대댓글 페이지 응답, ...] } 호출 순서.
  #   fail_on:       [ [호출 심볼, 오류 인스턴스], ... ] — 그 호출(:media_list·:comments·:replies)에서 오류를 한 번 던진다.
  #   usage:         last_usage로 돌려줄 값.
  # calls로 호출 기록을 본다: { method:, after:, ... }의 배열. calls_for(:comments)로 특정 호출만 본다.
  class FakeCollectionClient
    attr_reader :calls, :last_usage

    def initialize(media_pages: [], comment_pages: {}, reply_pages: {}, fail_on: [], usage: { call_count: 12 })
      @media_pages = Array(media_pages).dup
      @comment_pages = comment_pages.transform_values { |pages| Array(pages).dup }
      @reply_pages = reply_pages.transform_values { |pages| Array(pages).dup }
      @fail_on = Array(fail_on).dup
      @last_usage = usage
      @calls = []
    end

    def media_list(account_id:, **options)
      record(:media_list, account_id: account_id, after: options[:after], since: options[:since], limit: options[:limit])
      @media_pages.shift || CollectionTestData.paged([])
    end

    def comments(media_id:, **options)
      record(:comments, media_id: media_id.to_s, after: options[:after])
      (@comment_pages[media_id.to_s] || []).shift || CollectionTestData.paged([])
    end

    def replies(comment_id:, **options)
      record(:replies, comment_id: comment_id.to_s, after: options[:after])
      (@reply_pages[comment_id.to_s] || []).shift || CollectionTestData.paged([])
    end

    def calls_for(method)
      @calls.select { |call| call[:method] == method }
    end

    private

    def record(method, detail)
      @calls << { method: method }.merge(detail)
      index = @fail_on.index { |target, _error| target == method }
      raise @fail_on.delete_at(index)[1] if index
    end
  end

  # 가짜 Z.ai 클라이언트 — chat_json이 돌려줄 content를 들고 있다. 학습 서비스에 client:로 주입한다.
  #   fail_with: 오류 인스턴스 — 들어 있으면 그 오류를 던진다.
  # requests로 받은 요청(model·system·user·max_tokens)을 본다.
  class FakeZAiClient
    attr_reader :requests

    def initialize(content: nil, fail_with: nil)
      @content = content
      @fail_with = fail_with
      @requests = []
    end

    def chat_json(model:, system:, user:, max_tokens:, **_options)
      @requests << { model: model, system: system, user: user, max_tokens: max_tokens }
      raise @fail_with if @fail_with

      ZAi::Result.new(content: @content, finish_reason: "stop", usage: nil, raw: nil)
    end
  end

  # 말투 프로필 응답 본문(JSON 문자열) — 7항목. values로 일부 항목을 바꾼다(키를 빼면 검증 실패용).
  def profile_json(values = {})
    default = {
      "addressing" => "방문자에게 존댓말을 쓴다",
      "sentence_rhythm" => "짧은 1~2문장으로 답한다",
      "emoji" => "문장 끝에 이모지를 1개 쓴다",
      "expressions" => "'감사합니다'로 시작해 '좋은 하루 되세요'로 마무리한다",
      "hashtags" => "해시태그는 쓰지 않는다",
      "mentions" => "답글 앞에 @아이디를 붙인다",
      "avoid" => "반말과 과장된 표현은 쓰지 않는다"
    }
    JSON.generate(default.merge(values))
  end

  # 테스트 안에서 행마다 다른 ID를 주기 위한 일련번호(한 프로세스 안에서만 유일하면 충분하다).
  def next_number
    @sequence = (@sequence || 0) + 1
  end
end
