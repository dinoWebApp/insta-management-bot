require "net/http"
require "json"
require "uri"

module ZAi
  # Z.ai Chat Completions 클라이언트(공식 API만 사용 — SEC-006).
  # AI HTTP 호출은 이 클래스에서만 한다. 클라이언트 자체는 재시도하지 않고
  # 재시도는 호출하는 잡의 retry_on이 도메인 규칙(GEN-010·GEN-012)에 따라 수행한다(PRD 10.3).
  #
  # reasoning_effort 기본 low — 추론 깊이 조절(GLM-5.2+, PRD 10.2).
  # 로그에는 API 키·요청 본문(댓글 내용 포함)·응답 본문을 남기지 않는다(SEC-004).
  # 요청에 user_id(방문자 아이디)는 어떤 경우에도 포함하지 않는다(SEC-005).
  class Client
    ENDPOINT = "https://api.z.ai/api/paas/v4/chat/completions".freeze
    OPEN_TIMEOUT = 10
    READ_TIMEOUT = 120
    RETRYABLE_NETWORK_ERRORS = [
      Net::OpenTimeout,
      Net::ReadTimeout,
      Errno::ECONNRESET,
      Errno::ECONNREFUSED,
      SocketError,
      EOFError
    ].freeze

    # API 키 출처: Rails credentials(z_ai.api_key — 마스터 키로 암호화, PRD 10.2)
    def self.api_key
      Rails.application.credentials.dig(:z_ai, :api_key)
    end

    def self.configured?
      api_key.present?
    end

    def initialize(api_key: self.class.api_key)
      raise ConfigurationError, "Z.ai API 키가 설정되어 있지 않습니다" if api_key.blank?

      @api_key = api_key
    end

    # JSON 모드 요청. 성공 시 ZAi::Result(content는 문자열 — 파싱·검증은 호출자 몫).
    def chat_json(model:, system:, user:, max_tokens:, request_id: nil, temperature: nil,
                  reasoning_effort: "low")
      body = build_body(model: model, system: system, user: user, max_tokens: max_tokens,
                        request_id: request_id, temperature: temperature,
                        reasoning_effort: reasoning_effort)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      response = post(body)

      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      handle_response(response, model: model, request_id: request_id, elapsed: elapsed)
    end

    private

    def build_body(model:, system:, user:, max_tokens:, request_id:, temperature:, reasoning_effort:)
      body = {
        "model" => model,
        "messages" => [
          { "role" => "system", "content" => system },
          { "role" => "user", "content" => user }
        ],
        "response_format" => { "type" => "json_object" },
        "stream" => false,
        "max_tokens" => max_tokens
      }
      body["reasoning_effort"] = reasoning_effort unless reasoning_effort.nil?
      body["request_id"] = request_id unless request_id.nil?
      body["temperature"] = temperature unless temperature.nil?
      # user_id는 보내지 않는다(SEC-005).
      body
    end

    def post(body)
      uri = URI.parse(ENDPOINT)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT

      request = Net::HTTP::Post.new(uri.request_uri)
      request["Authorization"] = "Bearer #{@api_key}"
      request["Content-Type"] = "application/json"
      request.body = JSON.generate(body)

      begin
        http.request(request)
      rescue *RETRYABLE_NETWORK_ERRORS => e
        raise TransientError, "Z.ai 요청이 일시적으로 실패했습니다 (#{e.class.name.split('::').last})"
      end
    end

    def handle_response(response, model:, request_id:, elapsed:)
      log_safe(model: model, request_id: request_id, http_status: response.code.to_i, elapsed: elapsed)

      unless response.code.to_i == 200
        raise Error.from_response(http_status: response.code.to_i, body: response.body)
      end

      payload = parse_payload(response.body)
      choice = payload.is_a?(Hash) ? Array(payload["choices"]).first : nil
      message = choice.is_a?(Hash) ? choice["message"] : nil
      finish_reason = choice.is_a?(Hash) ? choice["finish_reason"] : nil
      content = message.is_a?(Hash) ? message["content"] : nil

      case finish_reason
      when "stop"
        # 성공 — content의 JSON 파싱·검증은 호출자 몫.
      when "sensitive"
        raise SensitiveContentError.new("민감 내용으로 응답이 차단되었습니다", code: 1301, http_status: 200)
      when "length"
        raise ResponseError.new("응답이 최대 토큰에 도달해 불완전합니다", code: nil, http_status: 200)
      when "network_error"
        raise TransientError.new("네트워크 오류로 응답이 완료되지 않았습니다", code: nil, http_status: 200)
      when "model_context_window_exceeded"
        raise InvalidRequestError.new("모델 컨텍스트 창을 초과했습니다", code: nil, http_status: 200)
      else
        raise ResponseError.new("알 수 없는 finish_reason: #{finish_reason.inspect}", code: nil, http_status: 200)
      end

      raise ResponseError.new("응답에 choices[0].message.content가 없습니다",
                              code: nil, http_status: 200) if content.blank?

      usage = payload["usage"].is_a?(Hash) ? payload["usage"] : nil
      Result.new(content: content, finish_reason: finish_reason, usage: usage, raw: nil)
    end

    def parse_payload(body)
      JSON.parse(body.to_s)
    rescue JSON::ParserError
      raise ResponseError.new("응답 본문을 파싱할 수 없습니다", code: nil, http_status: 200)
    end

    # SEC-004 — 요청·응답 본문과 API 키는 로그에 남기지 않는다.
    def log_safe(model:, request_id:, http_status:, elapsed:)
      Rails.logger.info(
        "[ZAi::Client] model=#{model} request_id=#{request_id.inspect} " \
        "http_status=#{http_status} elapsed=#{elapsed.round(3)}s"
      )
    end
  end
end
