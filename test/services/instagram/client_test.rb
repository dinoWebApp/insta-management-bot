require "test_helper"

module Instagram
  class ClientTest < ActiveSupport::TestCase
    TOKEN = "IGAAfake-token-0001"
    ACCOUNT_ID = "17841400000000001"
    ME_URL = %r{\Ahttps://graph\.instagram\.com/v27\.0/me(\?.*)?\z}
    REFRESH_URL = %r{\Ahttps://graph\.instagram\.com/refresh_access_token(\?.*)?\z}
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

    test "account_info는 GET /v27.0/me에 토큰과 필드를 쿼리로 보내고 해시를 반환한다 (SEC-006)" do
      stub_instagram(:get, "v27.0/me", json: { "id" => "1", "username" => "pro" })

      result = client.account_info

      assert_equal({ "id" => "1", "username" => "pro" }, result)
      assert_requested(:get, ME_URL) do |req|
        req.uri.to_s.include?("access_token=#{TOKEN}") &&
          req.uri.to_s.include?("fields=id,user_id,username,name,account_type,followers_count,media_count")
      end
    end

    test "media_list는 GET /v27.0/{계정ID}/media에 limit과 after를 보낸다 (SEC-006, COL-006)" do
      stub_instagram(:get, "v27.0/#{ACCOUNT_ID}/media", json: { "data" => [] })

      client.media_list(account_id: ACCOUNT_ID, limit: 50, after: "cX")

      media_url = %r{\Ahttps://graph\.instagram\.com/v27\.0/#{ACCOUNT_ID}/media(\?.*)?\z}
      assert_requested(:get, media_url) do |req|
        req.uri.to_s.include?("limit=50") && req.uri.to_s.include?("after=cX")
      end
    end

    test "comments는 replies 필드를 포함해 GET /v27.0/{게시글ID}/comments를 호출한다 (10.1.1)" do
      stub_instagram(:get, "v27.0/m1/comments", json: { "data" => [] })

      client.comments(media_id: "m1", limit: 50)

      comments_url = %r{\Ahttps://graph\.instagram\.com/v27\.0/m1/comments(\?.*)?\z}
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

      assert_requested(:get, %r{\Ahttps://graph\.instagram\.com/v27\.0/c1/replies(\?.*)?\z})
      assert_requested(:get, %r{\Ahttps://graph\.instagram\.com/v27\.0/m9(\?.*)?\z})
    end

    test "create_reply는 POST /v27.0/{댓글ID}/replies에 메시지를 URL 인코딩해 보낸다 (SEC-006)" do
      stub_instagram(:post, "v27.0/c1/replies", json: { "id" => "r1" })

      client.create_reply(comment_id: "c1", message: "안녕")

      replies_url = %r{\Ahttps://graph\.instagram\.com/v27\.0/c1/replies(\?.*)?\z}
      assert_requested(:post, replies_url) do |req|
        req.uri.to_s.include?("message=%EC%95%88%EB%85%95") && req.uri.to_s.include?("access_token=#{TOKEN}")
      end
    end

    test "delete_comment는 DELETE /v27.0/{댓글ID}를 호출한다 (SEC-006)" do
      stub_instagram(:delete, "v27.0/c1", json: { "success" => true })

      client.delete_comment(comment_id: "c1")

      assert_requested(:delete, %r{\Ahttps://graph\.instagram\.com/v27\.0/c1(\?.*)?\z})
    end

    test "refresh_token은 버전 경로 없는 refresh_access_token을 호출한다 (ACC-003)" do
      WebMock.stub_request(:get, REFRESH_URL).to_return(
        status: 200,
        body: { "access_token" => "new-token", "token_type" => "instagram", "expires_in" => 5_184_000 }.to_json
      )

      result = Client.refresh_token(access_token: TOKEN)

      assert_equal "new-token", result["access_token"]
      assert_requested(:get, REFRESH_URL) do |req|
        req.uri.to_s.include?("grant_type=ig_refresh_token") && req.uri.to_s.include?("access_token=#{TOKEN}")
      end
      assert_not_requested(:get, %r{\Ahttps://graph\.instagram\.com/v27\.0/refresh_access_token})
    end

    test "성공 응답의 사용량 헤더를 last_usage로 노출한다 (10.1.1)" do
      stub_instagram(:get, "v27.0/me", json: { "id" => "1" },
                     headers: { "x-business-use-case-usage" => USAGE_HEADER_JSON })

      client.account_info

      assert_equal(
        { call_count: 33, total_cputime: 1, total_time: 2, estimated_time_to_regain_access: 7 },
        client.last_usage
      )
    end

    test "사용량 헤더가 없으면 last_usage는 nil이다 (10.1.1)" do
      stub_instagram(:get, "v27.0/me", json: { "id" => "1" })

      client.account_info

      assert_nil client.last_usage
    end

    test "한도 초과 응답은 RateLimitError로 분류되고 복구 시간을 사용량 헤더에서 보강한다 (COL-004)" do
      stub_instagram(:get, "v27.0/me", status: 400,
                     json: { "error" => { "message" => "rate limit", "type" => "OAuthException", "code" => 4 } },
                     headers: { "x-business-use-case-usage" => USAGE_HEADER_JSON })

      error = assert_raises(RateLimitError) { client.account_info }

      assert_equal 4, error.code
      assert_equal 7, error.regain_access_in
    end

    test "2xx인데 JSON이 아니면 TransientError를 던진다 (10.3)" do
      stub_instagram(:get, "v27.0/me", json: "<html>not json</html>")

      assert_raises(TransientError) { client.account_info }
    end

    test "5xx이고 error 객체가 없으면 TransientError이고 http_status를 보존한다 (10.3)" do
      stub_instagram(:get, "v27.0/me", status: 503, json: {})

      error = assert_raises(TransientError) { client.account_info }

      assert_equal 503, error.http_status
    end

    test "4xx이고 error 객체가 없으면 ApiError를 던진다 (10.3)" do
      stub_instagram(:get, "v27.0/me", status: 400, json: {})

      assert_raises(ApiError) { client.account_info }
    end

    test "타임아웃과 연결 종료는 TransientError로 분류한다 (10.3)" do
      WebMock.stub_request(:get, ME_URL).to_timeout
      assert_raises(TransientError) { client.account_info }

      WebMock.reset!
      WebMock.stub_request(:get, ME_URL).to_raise(Errno::ECONNRESET)
      assert_raises(TransientError) { Client.new(access_token: TOKEN).account_info }
    end

    test "오류 응답에서도 HTTP 요청을 정확히 1번만 한다 — 재시도 없음 (10.3)" do
      WebMock.stub_request(:get, ME_URL).to_return(status: 503, body: "{}")

      assert_raises(TransientError) { client.account_info }

      assert_requested(:get, ME_URL, times: 1)
    end

    test "타임아웃에서도 HTTP 요청을 정확히 1번만 한다 — 재시도 없음 (10.3)" do
      WebMock.stub_request(:get, ME_URL).to_timeout

      assert_raises(TransientError) { client.account_info }

      assert_requested(:get, ME_URL, times: 1)
    end

    test "비-JSON 응답 로그에 토큰이 없다 (SEC-004)" do
      stub_instagram(:get, "v27.0/me", json: "<html>not json</html>")

      logs = capture_logs { assert_raises(TransientError) { client.account_info } }

      assert_not_includes logs, TOKEN
    end

    test "오류 응답 예외 메시지에 토큰이 없다 (SEC-004)" do
      stub_instagram(:get, "v27.0/me", status: 400,
                     json: { "error" => { "message" => "Invalid OAuth token", "type" => "OAuthException",
                                          "code" => 190, "fbtrace_id" => "abc" } })

      error = assert_raises(InvalidTokenError) { client.account_info }

      assert_not_includes error.message, TOKEN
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
