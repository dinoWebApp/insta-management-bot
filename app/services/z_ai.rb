# Z.ai 연동의 네임스페이스와 오류 계층.
# 디렉터리 z_ai/과 같은 이름의 명시적 네임스페이스 파일이다(Zeitwerk) —
# 오류 클래스를 모두 여기에 두어 어떤 클래스를 먼저 참조해도 함께 정의되게 한다.
module ZAi
  # Z.ai 연동 오류의 공통 기반. 오류 코드와 HTTP 상태를 함께 보관한다(SEC-004: 메시지에 키·본문을 넣지 않는다).
  class Error < StandardError
    attr_reader :code, :http_status

    def initialize(message = nil, code: nil, http_status: nil)
      @code = code
      @http_status = http_status
      super(message)
    end

    class << self
      # 오류 응답 JSON: {"error": {"code": 문자열(예: "1214"), "message": 문자열}}
      # error 객체가 없으면 HTTP 상태만으로 분류한다(10.2 오류 분류 · GEN-012 재시도 대상 구분 기반).
      def from_response(http_status:, body:)
        parsed = parse_body(body)
        error_obj = parsed.is_a?(Hash) ? parsed["error"] : nil

        if error_obj.is_a?(Hash)
          code = error_obj["code"]
          message = error_obj["message"].is_a?(String) ? error_obj["message"] : nil
          class_for_code(code).new(message, code: code, http_status: http_status)
        elsif http_status.to_i >= 500
          TransientError.new(nil, code: nil, http_status: http_status)
        else
          ResponseError.new(nil, code: nil, http_status: http_status)
        end
      end

      private

      def parse_body(body)
        JSON.parse(body.to_s)
      rescue JSON::ParserError
        nil
      end

      # 응답의 코드는 문자열로 온다(예: "1214", "1001" — 10.2 출처 Error Codes). 정수로 오는 경우도 같이 처리한다.
      def class_for_code(code)
        case code.to_s
        when "1000", "1001", "1003" then AuthenticationError
        when "1113" then BalanceError
        when "1301" then SensitiveContentError
        when "1210".."1215", "1261" then InvalidRequestError
        when "1302", "1305", "1308" then RateLimitError
        when "500", "1200", "1230", "1234" then TransientError
        else ResponseError
        end
      end
    end
  end

  # API 키가 설정되어 있지 않음(재시도 금지).
  class ConfigurationError < Error; end

  # 인증 실패 — code 1000, 1001, 1003 (재시도 금지, GEN-012).
  class AuthenticationError < Error; end

  # 잔액 부족 — code 1113 (재시도 금지, GEN-012).
  class BalanceError < Error; end

  # 민감 내용 차단 — code 1301, finish_reason "sensitive" (재시도 금지, GEN-012).
  class SensitiveContentError < Error; end

  # 잘못된 요청 — code 1210~1215, 1261 (재시도 금지, GEN-012).
  class InvalidRequestError < Error; end

  # 한도·과부하 — code 1302, 1305, 1308 (재시도 1회 대상, GEN-010).
  class RateLimitError < Error; end

  # 일시 오류 — code 500, 1200, 1230, 1234, HTTP 5xx, 타임아웃·네트워크 오류 (재시도 1회 대상, GEN-010).
  class TransientError < Error; end

  # 응답 형식이 맞지 않음(finish_reason 이상·content 없음·본문 파싱 불가).
  class ResponseError < Error; end
end
