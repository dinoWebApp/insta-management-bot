require "test_helper"

module Instagram
  class ErrorClassificationTest < ActiveSupport::TestCase
    def error_body(code, extra = {})
      {
        "error" => {
          "message" => "Invalid OAuth access token - Could not parse access token",
          "code" => code,
          "error_subcode" => 458,
          "fbtrace_id" => "abc"
        }.merge(extra)
      }.to_json
    end

    def classify(code, extra = {})
      Error.from_response(http_status: 400, body: error_body(code, extra))
    end

    test "코드 190과 102는 InvalidTokenError (10.1.1, ACC-005)" do
      assert_instance_of InvalidTokenError, classify(190)
      assert_instance_of InvalidTokenError, classify(102)
    end

    test "코드 3, 10, 200, 250, 299는 PermissionDeniedError (10.1.1)" do
      [ 3, 10, 200, 250, 299 ].each do |code|
        assert_instance_of PermissionDeniedError, classify(code), "code=#{code}"
      end
    end

    test "코드 4, 17, 32, 613, 80002는 RateLimitError (10.1.1, COL-004)" do
      [ 4, 17, 32, 613, 80_002 ].each do |code|
        assert_instance_of RateLimitError, classify(code), "code=#{code}"
      end
    end

    test "코드 368은 AccountRestrictedError (10.1.1, RPL-010)" do
      assert_instance_of AccountRestrictedError, classify(368)
    end

    test "코드 1과 2는 TransientError (10.1.1)" do
      assert_instance_of TransientError, classify(1)
      assert_instance_of TransientError, classify(2)
    end

    test "기타 코드에 is_transient: true면 TransientError (10.1.1)" do
      error = classify(9_999, "is_transient" => true)

      assert_instance_of TransientError, error
      assert error.is_transient
    end

    test "기타 코드에 is_transient가 없으면 ApiError (10.1.1)" do
      assert_instance_of ApiError, classify(9_999)
    end

    test "코드가 문자열로 와도 같은 분류한다 — to_i 정규화 (10.1.1)" do
      assert_instance_of InvalidTokenError, classify("190")
      assert_instance_of RateLimitError, classify("613")
      assert_instance_of AccountRestrictedError, classify("368")
    end

    test "오류 속성을 보존한다 — code·subcode·http_status·fbtrace_id (10.1.1)" do
      error = classify(190)

      assert_equal 190, error.code
      assert_equal 458, error.subcode
      assert_equal 400, error.http_status
      assert_equal "abc", error.fbtrace_id
    end

    test "모든 분류 클래스는 Instagram::Error의 자식이다 (10.1.1)" do
      [ InvalidTokenError, PermissionDeniedError, RateLimitError,
       AccountRestrictedError, TransientError, ApiError ].each do |klass|
        assert_operator klass, :<, Error, klass.name
      end
    end

    test "예외 메시지는 짧은 형식이고 응답 본문 전문을 담지 않는다 (SEC-004)" do
      error = classify(190)

      assert_match(/\AInvalidTokenError: /, error.message)
      assert_not_includes error.message, "fbtrace_id"
      assert_not_includes error.message, error_body(190)
    end
  end
end
