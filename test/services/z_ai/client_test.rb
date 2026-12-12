require "test_helper"

module ZAi
  class ClientTest < ActiveSupport::TestCase
    ENDPOINT = "https://api.z.ai/api/paas/v4/chat/completions"
    SYSTEM_TEXT = "지시"
    USER_TEXT = "질문"

    def success_body(finish_reason: "stop", content: "{\"a\":1}")
      {
        "choices" => [ { "message" => { "content" => content }, "finish_reason" => finish_reason } ],
        "usage" => { "prompt_tokens" => 10, "completion_tokens" => 5, "total_tokens" => 15 }
      }
    end

    def client
      @client ||= Client.new(api_key: "test-key")
    end

    def chat(**kwargs)
      client.chat_json(model: "glm-5.3-flash", system: SYSTEM_TEXT, user: USER_TEXT,
                       max_tokens: 300, **kwargs)
    end

    def stub_success(**opts)
      stub_z_ai(json: success_body(**opts))
    end

    def assert_requested_once_with(expected_keys, absent_keys = [])
      assert_requested(:post, ENDPOINT, times: 1) do |req|
        body = JSON.parse(req.body)
        expected_keys.all? { |k, v| body[k] == v } && absent_keys.all? { |k| !body.key?(k) }
      end
    end

    teardown { WebMock.reset! }

    test "chat_json은 JSON 모드 요청을 POST로 보낸다 (SEC-006)" do
      stub_success

      chat

      assert_requested(:post, ENDPOINT, times: 1) do |req|
        body = JSON.parse(req.body)
        auth = req.headers.transform_keys(&:downcase)["authorization"]
        auth == "Bearer test-key" &&
          body["model"] == "glm-5.3-flash" &&
          body["messages"] == [
            { "role" => "system", "content" => SYSTEM_TEXT },
            { "role" => "user", "content" => USER_TEXT }
          ] &&
          body["response_format"] == { "type" => "json_object" } &&
          body["stream"] == false &&
          body["max_tokens"] == 300
      end
    end

    test "요청 본문에 user_id를 포함하지 않는다 (SEC-005)" do
      stub_success

      chat

      assert_requested(:post, ENDPOINT) do |req|
        !JSON.parse(req.body).key?("user_id")
      end
    end

    test "request_id와 temperature는 주면 포함하고 안 주면 키 자체가 없다 (10.2)" do
      stub_success
      chat(request_id: "req-1", temperature: 0.7)
      assert_requested_once_with({ "request_id" => "req-1", "temperature" => 0.7 })

      WebMock.reset!
      stub_success
      chat
      assert_requested_once_with({}, %w[request_id temperature])
    end

    test "요청 본문에 reasoning_effort가 low로 실린다 (10.2)" do
      stub_success

      chat

      assert_requested_once_with({ "reasoning_effort" => "low" })
    end

    test "chat_json(reasoning_effort:)로 추론 깊이를 바꿔 보낼 수 있다 (10.2)" do
      stub_success

      chat(reasoning_effort: "high")

      assert_requested_once_with({ "reasoning_effort" => "high" })
    end

    test "reasoning_effort에 nil을 넘기면 키 자체가 없다 (10.2)" do
      stub_success

      chat(reasoning_effort: nil)

      assert_requested_once_with({}, %w[reasoning_effort])
    end

    test "성공하면 Result에 content·finish_reason·usage를 담아 반환한다 (10.2)" do
      stub_success

      result = chat

      assert_instance_of Result, result
      assert_equal "{\"a\":1}", result.content
      assert_equal "stop", result.finish_reason
      assert_equal({ "prompt_tokens" => 10, "completion_tokens" => 5, "total_tokens" => 15 }, result.usage)
    end

    test "finish_reason sensitive은 SensitiveContentError (10.2, GEN-012)" do
      stub_success(finish_reason: "sensitive")
      assert_raises(SensitiveContentError) { chat }
    end

    test "finish_reason length는 ResponseError (10.2)" do
      stub_success(finish_reason: "length")
      assert_raises(ResponseError) { chat }
    end

    test "finish_reason network_error는 TransientError (10.2)" do
      stub_success(finish_reason: "network_error")
      assert_raises(TransientError) { chat }
    end

    test "finish_reason model_context_window_exceeded는 InvalidRequestError (10.2)" do
      stub_success(finish_reason: "model_context_window_exceeded")
      assert_raises(InvalidRequestError) { chat }
    end

    test "알 수 없는 finish_reason은 ResponseError (10.2)" do
      stub_success(finish_reason: "weird")
      assert_raises(ResponseError) { chat }
    end

    test "content가 빈 문자열이면 ResponseError (10.2)" do
      stub_success(content: "")
      assert_raises(ResponseError) { chat }
    end

    test "2xx인데 본문이 JSON이 아니면 ResponseError (10.2)" do
      WebMock.stub_request(:post, ENDPOINT).to_return(status: 200, body: "<html>not json</html>")

      assert_raises(ResponseError) { chat }
    end

    test "타임아웃과 연결 종료는 TransientError로 분류한다 (10.3)" do
      WebMock.stub_request(:post, ENDPOINT).to_timeout
      assert_raises(TransientError) { chat }

      WebMock.reset!
      WebMock.stub_request(:post, ENDPOINT).to_raise(Errno::ECONNRESET)
      assert_raises(TransientError) { chat }
    end

    test "5xx 오류에서도 HTTP 요청을 정확히 1번만 한다 — 재시도 없음 (10.3)" do
      stub_z_ai(status: 500, json: { "error" => { "code" => "500", "message" => "server error" } })

      assert_raises(TransientError) { chat }

      assert_requested(:post, ENDPOINT, times: 1)
    end

    test "타임아웃에서도 HTTP 요청을 정확히 1번만 한다 — 재시도 없음 (10.3)" do
      WebMock.stub_request(:post, ENDPOINT).to_timeout

      assert_raises(TransientError) { chat }

      assert_requested(:post, ENDPOINT, times: 1)
    end

    test "성공·실패 로그에 API 키와 요청 본문이 없다 (SEC-004)" do
      stub_success
      logs = capture_logs { chat }

      assert_not_includes logs, "test-key"
      assert_not_includes logs, SYSTEM_TEXT
      assert_not_includes logs, USER_TEXT

      WebMock.reset!
      stub_z_ai(status: 401, json: { "error" => { "code" => "1001", "message" => "Auth failed" } })
      logs = capture_logs { assert_raises(AuthenticationError) { chat } }

      assert_not_includes logs, "test-key"
      assert_not_includes logs, SYSTEM_TEXT
      assert_not_includes logs, USER_TEXT
    end

    test "API 키가 비어 있거나 nil이면 ConfigurationError (10.2)" do
      assert_raises(ConfigurationError) { Client.new(api_key: "") }
      assert_raises(ConfigurationError) { Client.new(api_key: nil) }
    end

    test "credentials에 z_ai.api_key가 없으면 configured?가 false다 (10.2)" do
      original = Rails.application.credentials.config[:z_ai]
      Rails.application.credentials.config[:z_ai] = { api_key: "" }
      # Rails 8.1 credentials.dig는 별도 캐시(@options)를 쓴다 — 재구성해야 변경이 반영된다
      Rails.application.credentials.instance_variable_set(:@options, nil)
      assert_not Client.configured?
    ensure
      Rails.application.credentials.config[:z_ai] = original
      Rails.application.credentials.instance_variable_set(:@options, nil)
    end

    test "credentials에 z_ai.api_key가 있으면 configured?가 true다 (10.2)" do
      original = Rails.application.credentials.config[:z_ai]
      Rails.application.credentials.config[:z_ai] = { api_key: "fake-zai-key-for-true-path" }
      Rails.application.credentials.instance_variable_set(:@options, nil)
      assert Client.configured?
    ensure
      Rails.application.credentials.config[:z_ai] = original
      Rails.application.credentials.instance_variable_set(:@options, nil)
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
