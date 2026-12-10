require "test_helper"

module ZAi
  class ErrorClassificationTest < ActiveSupport::TestCase
    def error_body(code)
      { "error" => { "code" => code, "message" => "오류 응답" } }.to_json
    end

    def classify(code, http_status: 400)
      Error.from_response(http_status: http_status, body: error_body(code))
    end

    test "코드 1000, 1001, 1003은 AuthenticationError (10.2, GEN-012)" do
      %w[1000 1001 1003].each do |code|
        assert_instance_of AuthenticationError, classify(code), "code=#{code}"
      end
    end

    test "코드 1113은 BalanceError (10.2)" do
      assert_instance_of BalanceError, classify("1113")
    end

    test "코드 1301은 SensitiveContentError (10.2)" do
      assert_instance_of SensitiveContentError, classify("1301")
    end

    test "코드 1210~1215 각각과 1261은 InvalidRequestError (10.2)" do
      (%w[1210 1211 1212 1213 1214 1215] + [ "1261" ]).each do |code|
        assert_instance_of InvalidRequestError, classify(code), "code=#{code}"
      end
    end

    test "코드 1302, 1305, 1308은 RateLimitError (10.2, GEN-010)" do
      %w[1302 1305 1308].each do |code|
        assert_instance_of RateLimitError, classify(code), "code=#{code}"
      end
    end

    test "코드 500, 1200, 1230, 1234는 TransientError (10.2, GEN-010)" do
      %w[500 1200 1230 1234].each do |code|
        assert_instance_of TransientError, classify(code), "code=#{code}"
      end
    end

    test "그 밖의 코드는 ResponseError (10.2)" do
      assert_instance_of ResponseError, classify("9999")
    end

    test "코드가 정수로 와도 같은 분류한다 (10.2)" do
      assert_instance_of AuthenticationError, classify(1001)
      assert_instance_of InvalidRequestError, classify(1214)
      assert_instance_of RateLimitError, classify(1308)
      assert_instance_of TransientError, classify(1200)
    end

    test "error 객체가 없으면 HTTP 상태로 분류한다 — 5xx TransientError, 4xx ResponseError (10.2)" do
      transient = Error.from_response(http_status: 502, body: {}.to_json)
      response = Error.from_response(http_status: 422, body: {}.to_json)

      assert_instance_of TransientError, transient
      assert_equal 502, transient.http_status
      assert_instance_of ResponseError, response
      assert_equal 422, response.http_status
    end

    test "code와 http_status 속성을 보존한다 (10.2)" do
      error = classify("1214", http_status: 400)

      assert_equal "1214", error.code
      assert_equal 400, error.http_status
    end

    test "모든 분류 클래스는 ZAi::Error의 자식이다 (10.2)" do
      [ ConfigurationError, AuthenticationError, BalanceError, SensitiveContentError,
       InvalidRequestError, RateLimitError, TransientError, ResponseError ].each do |klass|
        assert_operator klass, :<, Error, klass.name
      end
    end
  end
end
