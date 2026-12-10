# frozen_string_literal: true

# Instagram Graph API 연동의 네임스페이스와 오류 계층(PRD 10.1.1 오류 분류).
# 디렉터리 instagram/과 같은 이름의 명시적 네임스페이스 파일이다(Zeitwerk) —
# 오류 클래스를 모두 여기에 두어 어떤 클래스를 먼저 참조해도 함께 정의되게 한다.
module Instagram
  # Instagram API with Unified Login 오류의 공통 기반 (PRD 10.1.1 오류 분류)
  class Error < StandardError
    # 응답 코드 10에 계정 유형 문구가 실려 오면 계정 유형 미충족(ACC-001)으로 구분한다.
    ACCOUNT_TYPE_MESSAGE_PATTERN = /account type/i

    attr_reader :code, :subcode, :http_status, :is_transient, :user_msg, :fbtrace_id

    def initialize(message = nil, code: nil, subcode: nil, http_status: nil,
                   is_transient: nil, user_msg: nil, fbtrace_id: nil)
      super(message)
      @code = code
      @subcode = subcode
      @http_status = http_status
      @is_transient = is_transient
      @user_msg = user_msg
      @fbtrace_id = fbtrace_id
    end

    class << self
      # 오류 응답 JSON(Hash)을 분류해 적절한 오류 인스턴스를 만든다.
      # body에 error 객체가 없으면 HTTP 상태만으로 분류한다.
      #   5xx → TransientError, 그 외 → ApiError
      def from_response(http_status:, body:)
        parsed = safe_parse(body)
        error = parsed.is_a?(Hash) ? parsed["error"] : nil

        unless error.is_a?(Hash)
          klass = http_status.to_i >= 500 ? TransientError : ApiError
          return klass.new(
            "Instagram API 오류 (HTTP #{http_status})",
            http_status: http_status
          )
        end

        code = error["code"].to_i
        klass = classify(code: code, is_transient: error["is_transient"])
        klass = promote_account_type(code: code, error: error) if klass == PermissionDeniedError
        klass.new(
          message_for(error, klass),
          code: code,
          subcode: error["error_subcode"],
          http_status: http_status,
          is_transient: error["is_transient"],
          user_msg: error["error_user_msg"],
          fbtrace_id: error["fbtrace_id"]
        )
      end

      private

      def safe_parse(body)
        JSON.parse(body)
      rescue JSON::ParserError, TypeError
        nil
      end

      def classify(code:, is_transient:)
        case code
        when 190, 102 then InvalidTokenError
        when 3, 10, 200..299 then PermissionDeniedError
        when 4, 17, 32, 613, 80_002 then RateLimitError
        when 368 then AccountRestrictedError
        when 1, 2 then TransientError
        else
          is_transient ? TransientError : ApiError
        end
      end

      # 코드 10 + 계정 유형 문구 → AccountTypeError(ACC-001). 다른 코드·문구는 기존 분류를 유지한다.
      def promote_account_type(code:, error:)
        text = [ error["error_user_msg"], error["message"] ].compact.join(" ")
        return AccountTypeError if code == 10 && text.match?(ACCOUNT_TYPE_MESSAGE_PATTERN)

        PermissionDeniedError
      end

      # 로그·화면 유출 방지(SEC-004): 응답 본문 전문은 메시지에 넣지 않는다.
      def message_for(error, klass)
        msg = error["error_user_msg"].presence || error["message"].presence ||
              klass.name
        "#{klass.name.split('::').last}: #{msg}"
      end
    end
  end

  # 토큰 무효·만료 (code 190, 102) — 봇 자동 정지·재연결 안내 (ACC-005)
  class InvalidTokenError < Error; end

  # 권한 부족 (code 3, 10, 200~299) — 필요한 권한 안내
  class PermissionDeniedError < Error; end

  # 계정 유형 미충족 (code 10 + "account type is not business or creator" 문구) —
  # 전문가 계정(비즈니스·크리에이터)만 연결할 수 있다 (ACC-001)
  class AccountTypeError < PermissionDeniedError; end

  # 호출 한도 초과 (code 4, 17, 32, 613, 80002) — 수집 일시 정지 후 복구 시각에 재개 (COL-004)
  class RateLimitError < Error
    # 복구까지 남은 분(estimated_time_to_regain_access). 없으면 nil — COL-004 복구 시각 계산용.
    attr_accessor :regain_access_in

    def initialize(message = nil, regain_access_in: nil, **kwargs)
      super(message, **kwargs)
      @regain_access_in = regain_access_in
    end
  end

  # 계정 제한·스팸 판정 (code 368) — 재시도 금지, 봇 자동 정지·경고 (RPL-010)
  class AccountRestrictedError < Error; end

  # 일시 오류 (code 1, 2, is_transient: true, 시간 초과·네트워크 오류, HTTP 5xx) — 상한 있는 재시도 대상
  class TransientError < Error; end

  # 그 외 미분류 — 호출자가 '알 수 없음'으로 실패 처리 (코드·하위 코드 보존)
  class ApiError < Error; end
end
