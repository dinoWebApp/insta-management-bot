# frozen_string_literal: true

require "test_helper"

module Instagram
  class ClientTest < ActiveSupport::TestCase
    TOKEN = "IGAAfake-token-0001"
    ACCOUNT_ID = "17841400000000001"
    ASSIGNED_URL = %r{\Ahttps://graph\.facebook\.com/v27\.0/me/assigned_instagram_accounts(\?.*)?\z}
    ME_URL = ASSIGNED_URL
    USAGE_HEADER_JSON = {
      "123" => [
        { "type" => "instagram", "call_count" => 33, "total_cputime" => 1,
          "total_time" => 2, "estimated_time_to_regain_access" => 7 }
      ]
    }.to_json

    teardown { WebMock.reset! }

    def client
      @client ||= Client.new(access_token: TOKEN)
    end

    test "assigned_accounts는 GET /v27.0/me/assigned_instagram_accounts에 토큰과 fields=id,username을 보내고 해시를 반환한다 (SEC-006)" do
      stub_instagram(:get, "v27.0/me/assigned_instagram_accounts",
                     json: { "data" => [ { "id" => ACCOUNT_ID, "username" => "pro" } ] })

      result = client.assigned_accounts

      assert_equal({ "data" => [ { "id" => ACCOUNT_ID, "username" => "pro" } ] }, result)
      assert_requested(:get, ASSIGNED_URL) do |req|
        req.uri.to_s.include?("access_token=#{TOKEN}") &&
          req.uri.to_s.include?("fields=id,username")
      end
    end

    test "account_info는 GET /v27.0/{계정ID}에 계정 필드를 보내고 해시를 반환한다 (SEC-006)" do
      stub_instagram(:get, "v27.0/#{ACCOUNT_ID}",
                     json: { "id" => ACCOUNT_ID, "username" => "pro" })

      result = client.account_info(account_id: ACCOUNT_ID)

      assert_equal({ "id" => ACCOUNT_ID, "username" => "pro" }, result)
      assert_requested(:get, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{ACCOUNT_ID}(\?.*)?\z}) do |req|
        req.uri.to_s.include?("fields=id,username,name,followers_count,media_count")
      end
    end

    test "account_info의 계정ID는 문자열이 아니어도 경로에 들어간다 (SEC-006)" do
      stub_instagram(:get, "v27.0/#{ACCOUNT_ID}", json: { "id" => ACCOUNT_ID })

      client.account_info(account_id: 17_841_400_000_000_001)

      assert_requested(:get, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{ACCOUNT_ID}(\?.*)?\z})
    end

    test "media_list는 GET /v27.0/{계정ID}/media에 limit과 after만 보낸다 — since·until 없음 (SEC-006, COL-006, D7)" do
      stub_instagram(:get, "v27.0/#{ACCOUNT_ID}/media", json: { "data" => [] })

      client.media_list(account_id: ACCOUNT_ID, limit: 50, after: "cX")

      media_url = %r{\Ahttps://graph\.facebook\.com/v27\.0/#{ACCOUNT_ID}/media(\?.*)?\z}
      assert_requested(:get, media_url) do |req|
        req.uri.to_s.include?("limit=50") && req.uri.to_s.include?("after=cX") &&
          !req.uri.to_s.include?("since=") && !req.uri.to_s.include?("until=")
      end
    end

    test "MEDIA_FIELDS에 caption과 media_product_type이 있고 기본 fields 매개변수에 둘 다 들어간다 (10.1.1, COL-003)" do
      assert_includes Client::MEDIA_FIELDS, "caption"
      assert_includes Client::MEDIA_FIELDS, "media_product_type"

      stub_instagram(:get, "v27.0/#{ACCOUNT_ID}/media", json: { "data" => [] })

      client.media_list(account_id: ACCOUNT_ID)

      media_url = %r{\Ahttps://graph\.facebook\.com/v27\.0/#{ACCOUNT_ID}/media(\?.*)?\z}
      assert_requested(:get, media_url) do |req|
        req.uri.to_s.include?("caption") && req.uri.to_s.include?("media_product_type")
      end
    end

    test "media_list는 since·until_ts를 요청 쿼리 since·until로 보낸다 (10.1.1, COL-003)" do
      stub_instagram(:get, "v27.0/#{ACCOUNT_ID}/media", json: { "data" => [] })

      client.media_list(account_id: ACCOUNT_ID, since: 1_700_000_000, until_ts: 1_700_086_400)

      media_url = %r{\Ahttps://graph\.facebook\.com/v27\.0/#{ACCOUNT_ID}/media(\?.*)?\z}
      assert_requested(:get, media_url) do |req|
        req.uri.to_s.include?("since=1700000000") && req.uri.to_s.include?("until=1700086400")
      end
    end

    test "comments는 replies 필드를 포함해 GET /v27.0/{게시글ID}/comments를 호출한다 (10.1.1)" do
      stub_instagram(:get, "v27.0/m1/comments", json: { "data" => [] })

      client.comments(media_id: "m1", limit: 50)

      comments_url = %r{\Ahttps://graph\.facebook\.com/v27\.0/m1/comments(\?.*)?\z}
      assert_requested(:get, comments_url) do |req|
        req.uri.to_s.include?("limit=50") &&
          req.uri.to_s.include?("replies%7Bid,text,username,from,timestamp,like_count,hidden%7D")
      end
    end

    test "replies와 media는 각각의 경로를 호출한다 (SEC-006)" do
      stub_instagram(:get, "v27.0/c1/replies", json: { "data" => [] })
      stub_instagram(:get, "v27.0/m9", json: { "id" => "m9" })

      client.replies(comment_id: "c1")
      client.media(media_id: "m9")

      assert_requested(:get, %r{\Ahttps://graph\.facebook\.com/v27\.0/c1/replies(\?.*)?\z})
      assert_requested(:get, %r{\Ahttps://graph\.facebook\.com/v27\.0/m9(\?.*)?\z})
    end

    test "create_reply는 POST /v27.0/{댓글ID}/replies에 메시지를 POST 본문 JSON으로 보낸다 (SEC-006·10.1.1)" do
      stub_instagram(:post, "v27.0/c1/replies", json: { "id" => "r1" })

      client.create_reply(comment_id: "c1", message: "안녕")

      replies_url = %r{\Ahttps://graph\.facebook\.com/v27\.0/c1/replies(\?.*)?\z}
      assert_requested(:post, replies_url) do |req|
        JSON.parse(req.body) == { "message" => "안녕" } && req.uri.to_s.include?("access_token=#{TOKEN}")
      end
    end

    test "create_reply는 성공 응답의 답글 id를 문자열로 반환한다 (10.1.1·RPL-007)" do
      stub_instagram(:post, "v27.0/c2/replies", json: { "id" => "reply-99" })

      result = client.create_reply(comment_id: "c2", message: "감사합니다")

      assert_equal "reply-99", result
    end

    test "comment는 발송 직전 확인용 GET /v27.0/{댓글ID}에 fields를 보내고 응답을 반환한다 (RPL-004)" do
      body = { "id" => "c1", "hidden" => false, "timestamp" => "2026-12-12T09:00:00+0000" }
      stub_instagram(:get, "v27.0/c1", json: body)

      result = client.comment(comment_id: "c1")

      assert_equal body.stringify_keys, result
      assert_requested(:get, %r{\Ahttps://graph\.facebook\.com/v27\.0/c1(\?.*)?\z}) do |req|
        req.uri.to_s.include?("fields=") &&
          req.uri.to_s.include?("id,hidden,timestamp,replies%7Bfrom,id,timestamp%7D")
      end
    end

    test "comment는 fields 지정을 쿼리로 전달한다 (RPL-004)" do
      stub_instagram(:get, "v27.0/c3", json: { "id" => "c3", "hidden" => true })

      result = client.comment(comment_id: "c3", fields: "id,hidden")

      assert_equal({ "id" => "c3", "hidden" => true }, result)
      assert_requested(:get, %r{\Ahttps://graph\.facebook\.com/v27\.0/c3(\?.*)?\z}) do |req|
        req.uri.to_s.include?("fields=id,hidden")
      end
    end

    test "delete_comment는 DELETE /v27.0/{댓글ID}를 호출한다 (SEC-006)" do
      stub_instagram(:delete, "v27.0/c1", json: { "success" => true })

      client.delete_comment(comment_id: "c1")

      assert_requested(:delete, %r{\Ahttps://graph\.facebook\.com/v27\.0/c1(\?.*)?\z})
    end

    test "성공 응답의 사용량 헤더를 last_usage로 노출한다 (10.1.1)" do
      stub_instagram(:get, "v27.0/me/assigned_instagram_accounts", json: { "data" => [] },
                     headers: { "x-business-use-case-usage" => USAGE_HEADER_JSON })

      client.assigned_accounts

      assert_equal(
        { call_count: 33, total_cputime: 1, total_time: 2, estimated_time_to_regain_access: 7 },
        client.last_usage
      )
    end

    test "사용량 헤더가 없으면 last_usage는 nil이다 (10.1.1)" do
      stub_instagram(:get, "v27.0/me/assigned_instagram_accounts", json: { "data" => [] })

      client.assigned_accounts

      assert_nil client.last_usage
    end

    test "한도 초과 응답은 RateLimitError로 분류되고 복구 시간을 사용량 헤더에서 보강한다 (COL-004)" do
      stub_instagram(:get, "v27.0/me/assigned_instagram_accounts", status: 400,
                     json: { "error" => { "message" => "rate limit", "type" => "OAuthException", "code" => 4 } },
                     headers: { "x-business-use-case-usage" => USAGE_HEADER_JSON })

      error = assert_raises(RateLimitError) { client.assigned_accounts }

      assert_equal 4, error.code
      assert_equal 7, error.regain_access_in
    end

    test "2xx인데 JSON이 아니면 TransientError를 던진다 (10.3)" do
      stub_instagram(:get, "v27.0/me/assigned_instagram_accounts", json: "<html>not json</html>")

      assert_raises(TransientError) { client.assigned_accounts }
    end

    test "5xx이고 error 객체가 없으면 TransientError이고 http_status를 보존한다 (10.3)" do
      stub_instagram(:get, "v27.0/me/assigned_instagram_accounts", status: 503, json: {})

      error = assert_raises(TransientError) { client.assigned_accounts }

      assert_equal 503, error.http_status
    end

    test "4xx이고 error 객체가 없으면 ApiError를 던진다 (10.3)" do
      stub_instagram(:get, "v27.0/me/assigned_instagram_accounts", status: 400, json: {})

      assert_raises(ApiError) { client.assigned_accounts }
    end

    test "타임아웃과 연결 종료는 TransientError로 분류한다 (10.3)" do
      WebMock.stub_request(:get, ME_URL).to_timeout
      assert_raises(TransientError) { client.assigned_accounts }

      WebMock.reset!
      WebMock.stub_request(:get, ME_URL).to_raise(Errno::ECONNRESET)
      assert_raises(TransientError) { Client.new(access_token: TOKEN).assigned_accounts }
    end

    test "오류 응답에서도 HTTP 요청을 정확히 1번만 한다 — 재시도 없음 (10.3)" do
      WebMock.stub_request(:get, ME_URL).to_return(status: 503, body: "{}")

      assert_raises(TransientError) { client.assigned_accounts }

      assert_requested(:get, ME_URL, times: 1)
    end

    test "타임아웃에서도 HTTP 요청을 정확히 1번만 한다 — 재시도 없음 (10.3)" do
      WebMock.stub_request(:get, ME_URL).to_timeout

      assert_raises(TransientError) { client.assigned_accounts }

      assert_requested(:get, ME_URL, times: 1)
    end

    test "비-JSON 응답 로그에 토큰이 없다 (SEC-004)" do
      stub_instagram(:get, "v27.0/me/assigned_instagram_accounts", json: "<html>not json</html>")

      logs = capture_logs { assert_raises(TransientError) { client.assigned_accounts } }

      assert_not_includes logs, TOKEN
    end

    test "오류 응답 예외 메시지에 토큰이 없다 (SEC-004)" do
      stub_instagram(:get, "v27.0/me/assigned_instagram_accounts", status: 400,
                     json: { "error" => { "message" => "Invalid OAuth token", "type" => "OAuthException",
                                          "code" => 190, "fbtrace_id" => "abc" } })

      error = assert_raises(InvalidTokenError) { client.assigned_accounts }

      assert_not_includes error.message, TOKEN
    end

    test "오류 응답 시 경로·http_status·오류 코드를 warn 로그에 남기고 토큰은 남기지 않는다 (SEC-004 — 2026-12-16 운영 실측)" do
      stub_instagram(:get, "v27.0/me/assigned_instagram_accounts", status: 400,
                     json: { "error" => { "message" => "Invalid OAuth token", "type" => "OAuthException",
                                          "code" => 190, "fbtrace_id" => "abc" } })

      logs = capture_logs { assert_raises(InvalidTokenError) { client.assigned_accounts } }

      assert_includes logs, "http_status=400"
      assert_includes logs, "code=190"
      assert_includes logs, "me/assigned_instagram_accounts"
      assert_not_includes logs, TOKEN
    end

    test "타임아웃 시 예외 클래스를 warn 로그에 남긴다 (2026-12-16 운영 실측)" do
      WebMock.stub_request(:get, ME_URL).to_timeout

      logs = capture_logs { assert_raises(TransientError) { client.assigned_accounts } }

      assert_includes logs, "Net::OpenTimeout"
      assert_not_includes logs, TOKEN
    end

    # === 발송 실패 분류 — create_reply 오류의 failure_kind 매핑 (10.1.1 표) ===
    # 실제 요청을 보내 오류 클래스를 만들어 분류를 단언한다(외부 호출은 스텁으로 차단).

    def stub_reply_failure(code:, error_message: "oops", is_transient: nil)
      stub_instagram(:post, "v27.0/c1/replies", status: 400,
                     json: { "error" => { "message" => error_message, "type" => "OAuthException",
                                          "code" => code, "is_transient" => is_transient } })
      client.create_reply(comment_id: "c1", message: "감사합니다")
    rescue Instagram::Error => e
      e
    end

    test "계정 제한(코드 368)은 account_restricted로 분류된다 — RPL-010 자동 정지 근거 (10.1.1)" do
      error = stub_reply_failure(code: 368)

      assert_kind_of AccountRestrictedError, error
      assert_equal "account_restricted", Instagram.reply_failure_kind(error)
    end

    test "토큰 오류(코드 190·102)는 auth로 분류된다 (10.1.1)" do
      [ 190, 102 ].each do |code|
        error = stub_reply_failure(code: code)

        assert_kind_of InvalidTokenError, error
        assert_equal "auth", Instagram.reply_failure_kind(error)
      end
    end

    test "일시 오류 계열(코드 1·2·4·17)은 temporary로 분류된다 (10.1.1)" do
      { 1 => TransientError, 2 => TransientError, 4 => RateLimitError, 17 => RateLimitError }.each do |code, klass|
        error = stub_reply_failure(code: code)

        assert_kind_of klass, error
        assert_equal "temporary", Instagram.reply_failure_kind(error)
      end
    end

    test "네트워크 오류는 temporary로 분류된다 (10.1.1)" do
      WebMock.stub_request(:post, %r{\A#{Regexp.escape(ExternalApiStubs::INSTAGRAM_BASE_URL)}/v27\.0/c1/replies(\?.*)?\z})
             .to_raise(Errno::ECONNRESET)

      error = assert_raises(Instagram::Error) { client.create_reply(comment_id: "c1", message: "감사합니다") }

      assert_equal "temporary", Instagram.reply_failure_kind(error)
    end

    test "미분류 코드는 unknown으로 분류된다 (10.1.1)" do
      error = stub_reply_failure(code: 999)

      assert_kind_of ApiError, error
      assert_equal "unknown", Instagram.reply_failure_kind(error)
    end

    test "대상 댓글 삭제·숨김(ReplyTargetError)은 target_gone으로 분류된다 (10.1.1)" do
      error = Instagram::ReplyTargetError.new("대상 없음", code: 100)

      assert_equal "target_gone", Instagram.reply_failure_kind(error)
    end

    test "Error로 감싸지 않은 예외는 temporary로 분류된다 (10.1.1)" do
      assert_equal "temporary", Instagram.reply_failure_kind(StandardError.new("boom"))
    end

    # === 게시글 발행(F10) — 캐러셀 3단계 메서드·발행 전용 오류 재분류 (PUB-004) ===

    def stub_publish_failure(code:, error_message: "oops")
      stub_instagram(:post, "v27.0/#{ACCOUNT_ID}/media", status: 400,
                     json: { "error" => { "message" => error_message, "type" => "OAuthException", "code" => code } })
      client.media_container(account_id: ACCOUNT_ID, image_url: "https://ex.test/1.jpg")
    rescue Instagram::Error => e
      e
    end

    test "media_container는 POST /v27.0/{계정ID}/media에 image_url·is_carousel_item을 보내고 id를 반환한다" do
      stub_instagram(:post, "v27.0/#{ACCOUNT_ID}/media", json: { "id" => "child-1" })

      result = client.media_container(account_id: ACCOUNT_ID, image_url: "https://ex.test/1.jpg")

      assert_equal "child-1", result
      assert_requested(:post, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{ACCOUNT_ID}/media(\?.*)?\z}) do |req|
        req.uri.to_s.include?("image_url=") && req.uri.to_s.include?("is_carousel_item=false")
      end
    end

    test "media_container의 is_carousel_item=true는 캐러셀 자식용이다" do
      stub_instagram(:post, "v27.0/#{ACCOUNT_ID}/media", json: { "id" => "child-2" })

      client.media_container(account_id: ACCOUNT_ID, image_url: "https://ex.test/2.jpg", is_carousel_item: true)

      assert_requested(:post, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{ACCOUNT_ID}/media(\?.*)?\z}) do |req|
        req.uri.to_s.include?("is_carousel_item=true")
      end
    end

    test "carousel_container는 media_type=CAROUSEL과 children(쉼표 결합)을 보낸다" do
      stub_instagram(:post, "v27.0/#{ACCOUNT_ID}/media", json: { "id" => "carousel-1" })

      result = client.carousel_container(account_id: ACCOUNT_ID, children: %w[child-1 child-2])

      assert_equal "carousel-1", result
      assert_requested(:post, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{ACCOUNT_ID}/media(\?.*)?\z}) do |req|
        req.uri.to_s.include?("media_type=CAROUSEL") && req.uri.to_s.include?("children=child-1,child-2")
      end
    end

    test "media_status는 GET /v27.0/{컨테이너ID}?fields=status_code로 status_code를 반환한다" do
      stub_instagram(:get, "v27.0/container-1", json: { "status_code" => "FINISHED" })

      result = client.media_status(creation_id: "container-1")

      assert_equal "FINISHED", result
      assert_requested(:get, %r{\Ahttps://graph\.facebook\.com/v27\.0/container-1(\?.*)?\z}) do |req|
        req.uri.to_s.include?("fields=status_code")
      end
    end

    test "media_publish는 POST /v27.0/{계정ID}/media_publish에 creation_id를 보내고 게시된 미디어 id를 반환한다 (PUB-002)" do
      stub_instagram(:post, "v27.0/#{ACCOUNT_ID}/media_publish", json: { "id" => "post-9" })

      result = client.media_publish(account_id: ACCOUNT_ID, creation_id: "carousel-1")

      assert_equal "post-9", result
      assert_requested(:post, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{ACCOUNT_ID}/media_publish(\?.*)?\z}) do |req|
        req.uri.to_s.include?("creation_id=carousel-1")
      end
    end

    test "발행에서 권한 오류(code 10)는 PublishPermissionError로 재분류된다 (PUB-004)" do
      error = stub_publish_failure(code: 10, error_message: "no permission")

      assert_kind_of PublishPermissionError, error
      assert_kind_of PermissionDeniedError, error
      assert_equal 10, error.code
    end

    test "발행에서 한도 오류(code 4·32)는 PublishRateLimitError로 재분류된다 (PUB-006)" do
      [ 4, 32 ].each do |code|
        error = stub_publish_failure(code: code)

        assert_kind_of PublishRateLimitError, error
        assert_kind_of RateLimitError, error
        assert_equal code, error.code
      end
    end

    test "발행에서 일시 오류(5xx·타임아웃)는 TransientError 그대로 올라온다 — 재시도 가능 (PUB-004)" do
      stub_instagram(:post, "v27.0/#{ACCOUNT_ID}/media", status: 503, json: {})

      assert_raises(TransientError) do
        client.media_container(account_id: ACCOUNT_ID, image_url: "https://ex.test/1.jpg")
      end

      WebMock.reset!
      WebMock.stub_request(:post, %r{\Ahttps://graph\.facebook\.com/v27\.0/#{ACCOUNT_ID}/media(\?.*)?\z}).to_timeout

      assert_raises(TransientError) do
        Client.new(access_token: TOKEN).media_container(account_id: ACCOUNT_ID, image_url: "https://ex.test/1.jpg")
      end
    end

    private

    def capture_logs
      io = StringIO.new
      original = Rails.logger
      Rails.logger = ActiveSupport::Logger.new(io)
      yield
      io.string
    ensure
      Rails.logger = original
    end
  end
end
