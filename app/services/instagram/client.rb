# frozen_string_literal: true

require "net/http"
require "json"
require "uri"

module Instagram
  # Instagram API with Unified Login 클라이언트 (PRD 10.1.1 구현 계약).
  # 호스트는 graph.facebook.com이고, 토큰은 Business Integration System User
  # Access Token(갱신 API 없음 — ACC-003)이다. `/me`는 인스타그램 계정이 아니라
  # 시스템 사용자를 가리키므로 계정 식별자는 assigned_accounts에서 얻는다.
  # 외부 HTTP 호출은 이 클래스에서만 일어난다. 재시도는 하지 않는다 —
  # 재시도는 호출하는 잡의 retry_on 몫이다 (PRD 10.3).
  class Client
    BASE_URL = "https://graph.facebook.com".freeze
    API_VERSION = "v27.0".freeze
    OPEN_TIMEOUT = 10
    READ_TIMEOUT = 20

    ASSIGNED_ACCOUNT_FIELDS = %w[id username].freeze
    ACCOUNT_FIELDS = %w[id username name followers_count media_count].freeze
    # caption·media_product_type은 2026-12-11 실연결에서 조회를 확인했다(10.1.1).
    MEDIA_FIELDS = %w[id media_type media_product_type media_url permalink caption timestamp comments_count alt_text].freeze
    COMMENT_FIELDS = %w[id text username from timestamp like_count hidden parent_id replies{id,text,username,from,timestamp,like_count,hidden}].freeze
    REPLY_FIELDS = %w[id text username from timestamp like_count hidden].freeze

    TRANSIENT_EXCEPTIONS = [
      Net::OpenTimeout,
      Net::ReadTimeout,
      Errno::ECONNRESET,
      Errno::ECONNREFUSED,
      SocketError,
      EOFError
    ].freeze

    USAGE_HEADER = "x-business-use-case-usage"

    attr_reader :last_usage

    def initialize(access_token:)
      @access_token = access_token
    end

    # GET /{버전}/me/assigned_instagram_accounts → data[].
    # `/me`는 인스타그램 계정이 아니라 시스템 사용자이므로, 계정 식별자는 여기서 얻는다.
    def assigned_accounts(fields: ASSIGNED_ACCOUNT_FIELDS)
      get(path: "me/assigned_instagram_accounts", params: { "fields" => fields.join(",") })
    end

    # GET /{버전}/{계정ID} — 계정ID는 assigned_accounts 결과의 id(문자열 변환).
    def account_info(account_id:, fields: ACCOUNT_FIELDS)
      get(path: account_id.to_s, params: { "fields" => fields.join(",") })
    end

    # GET /{버전}/{계정ID}/media — 시각 조건 since·until(유닉스 초)은 2026-12-11 실연결에서
    # 적용을 확인했다(10.1.1) — since는 그 시각 이후, until은 이전 글.
    # `until`은 Ruby 예약어라 키워드 이름으로 쓸 수 없어 until_ts로 받는다.
    def media_list(account_id:, fields: MEDIA_FIELDS, limit: nil, after: nil, since: nil, until_ts: nil)
      get(path: "#{account_id}/media", params: {
        "fields" => fields.join(","),
        "limit" => limit,
        "after" => after,
        "since" => since,
        "until" => until_ts
      })
    end

    # GET /{버전}/{게시글ID}
    def media(media_id:, fields: MEDIA_FIELDS)
      get(path: media_id, params: { "fields" => fields.join(",") })
    end

    # GET /{버전}/{게시글ID}/comments — limit 최대 50은 호출자가 지킨다.
    def comments(media_id:, fields: COMMENT_FIELDS, limit: nil, after: nil)
      get(path: "#{media_id}/comments", params: {
        "fields" => fields.join(","),
        "limit" => limit,
        "after" => after
      })
    end

    # GET /{버전}/{댓글ID} — 발송 직전 확인용(RPL-004: 존재·숨김·운영자 답변 여부)
    def comment(comment_id:, fields: "id,hidden,timestamp,replies{from,id,timestamp}")
      get(path: comment_id.to_s, params: { "fields" => fields })
    end

    # GET /{버전}/{댓글ID}/replies
    def replies(comment_id:, fields: REPLY_FIELDS, limit: nil, after: nil)
      get(path: "#{comment_id}/replies", params: {
        "fields" => fields.join(","),
        "limit" => limit,
        "after" => after
      })
    end

    # POST /{버전}/{댓글ID}/replies → 성공 응답의 답글 id(문자열).
    # message는 POST 본문 JSON으로 보낸다(3단계 확정 — URL 쿼리 방식을 교체, PRD 10.1.1).
    # access_token은 기존처럼 쿼리 매개변수로 보낸다.
    def create_reply(comment_id:, message:)
      response = post(path: "#{comment_id}/replies", body: { "message" => message })
      response["id"].to_s
    end

    # DELETE /{버전}/{댓글ID}
    def delete_comment(comment_id:)
      delete(path: comment_id)
    end

    # === 게시글 발행(F10) — 캐러셀 3단계: 자식 컨테이너 → 캐러셀 컨테이너 → media_publish ===
    # 권한·한도 오류는 발행 전용 오류(PublishPermissionError·PublishRateLimitError)로 재분류해
    # 호출자(PublishService)가 재시도 가능 여부(PUB-004)를 판정하게 한다.
    # 일시 오류(타임아웃·5xx·JSON 깨짐)는 기존 TransientError 그대로 올라간다.

    # POST /{버전}/{계정ID}/media — 사진 1장의 자식 컨테이너 생성 → 컨테이너 id.
    # caption은 단일 사진 발행 때만 넣는다(캐러셀은 자식 컨테이너에 caption을 보내지 않는다 —
    # Graph API 규약상 캡션은 캐러셀 컨테이너에 한 번 실린다).
    def media_container(account_id:, image_url:, is_carousel_item: false, caption: nil)
      params = { "image_url" => image_url, "is_carousel_item" => is_carousel_item }
      params["caption"] = caption if caption.present?
      publish_post(path: "#{account_id}/media", params: params)["id"].to_s
    end

    # POST /{버전}/{계정ID}/media — media_type=CAROUSEL 컨테이너 생성 → 컨테이너 id.
    # children은 자식 컨테이너 id 목록(쉼표 결합은 여기서 한다). 캡션은 이 컨테이너에 실린다.
    def carousel_container(account_id:, children:, caption: nil)
      params = { "media_type" => "CAROUSEL", "children" => Array(children).join(",") }
      params["caption"] = caption if caption.present?
      publish_post(path: "#{account_id}/media", params: params)["id"].to_s
    end

    # GET /{버전}/{컨테이너ID}?fields=status_code → status_code 문자열
    # (FINISHED가 되어야 media_publish 가능 — 플랜 10.1.1 발행 사양).
    def media_status(creation_id:)
      get(path: creation_id.to_s, params: { "fields" => "status_code" })["status_code"].to_s
    end

    # POST /{버전}/{계정ID}/media_publish — 컨테이너를 실제 게시물로 발행 → 게시된 미디어 id.
    # 이 id가 반환된 직후에만 발행 완료로 표시한다(PUB-002 — RPL-007 준용).
    def media_publish(account_id:, creation_id:)
      publish_post(path: "#{account_id}/media_publish", params: { "creation_id" => creation_id })["id"].to_s
    end

    private

    def get(path:, params: {})
      request(method: :get, path: path, params: params)
    end

    def post(path:, params: {}, body: nil)
      request(method: :post, path: path, params: params, body: body)
    end

    def delete(path:)
      request(method: :delete, path: path)
    end

    # 발행 메서드 공용 — 오류 중 권한(code 10 계열)·한도(code 4·32 계열)를 발행 전용
    # 오류로 바꿔 올린다. 속성(code·subcode·http_status 등)을 그대로 옮긴다(PUB-004).
    def publish_post(path:, params:)
      request(method: :post, path: path, params: params)
    rescue PermissionDeniedError => e
      raise PublishPermissionError.new(e.message, code: e.code, subcode: e.subcode,
                                       http_status: e.http_status, is_transient: e.is_transient,
                                       user_msg: e.user_msg, fbtrace_id: e.fbtrace_id)
    rescue RateLimitError => e
      raise PublishRateLimitError.new(e.message, regain_access_in: e.regain_access_in,
                                      code: e.code, subcode: e.subcode,
                                      http_status: e.http_status, is_transient: e.is_transient,
                                      user_msg: e.user_msg, fbtrace_id: e.fbtrace_id)
    end

    def request(method:, path:, params: {}, body: nil)
      uri = build_uri(path: path, params: params)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT

      req = build_request(method, uri)
      set_body(req, body) if body
      response = perform(http, req)
      handle_response(response, method, uri.path)
    rescue *TRANSIENT_EXCEPTIONS => e
      log_failure(method, uri.path, "no-http-status", e.class.name)
      raise TransientError, transient_message(e)
    end

    def build_uri(path:, params:)
      uri = URI.parse("#{BASE_URL}/#{API_VERSION}/#{path}")
      query = { "access_token" => @access_token }.merge(params.compact)
      uri.query = URI.encode_www_form(query)
      uri
    end

    def build_request(method, uri)
      case method
      when :post then Net::HTTP::Post.new(uri.request_uri)
      when :delete then Net::HTTP::Delete.new(uri.request_uri)
      else Net::HTTP::Get.new(uri.request_uri)
      end
    end

    # POST 본문(JSON) — create_reply의 message 등. 토큰은 쿼리로만 보낸다(SEC-004).
    def set_body(req, body)
      req["Content-Type"] = "application/json"
      req.body = JSON.generate(body)
    end

    def perform(http, req)
      http.request(req)
    end

    def handle_response(response, method, path)
      store_last_usage(response["#{USAGE_HEADER}"])
      body = response.body.to_s

      unless response.code.to_i.between?(200, 299)
        error = Error.from_response(http_status: response.code.to_i, body: body)
        log_failure(method, path, response.code, "#{error.class.name.split('::').last} code=#{error.code}")
        attach_regain_access(error)
        raise error
      end

      JSON.parse(body)
    rescue JSON::ParserError
      # 2xx인데 JSON이 아니면 비정상 응답 — 일시 오류로 분류한다.
      log_failure(method, path, response.code, "non-json-body")
      raise TransientError, "Instagram API가 JSON이 아닌 응답을 반환했습니다 (HTTP #{response.code})"
    end

    def store_last_usage(header_value)
      @last_usage = parse_usage(header_value)
    end

    # 헤더 형태: {"<business-id>":[{"type":"instagram","call_count":..,...}]}
    def parse_usage(header_value)
      return nil if header_value.blank?

      entries = JSON.parse(header_value).values.flatten
      entry = entries.find { |e| e.is_a?(Hash) && e["type"] == "instagram" }
      return nil unless entry

      {
        call_count: entry["call_count"],
        total_cputime: entry["total_cputime"],
        total_time: entry["total_time"],
        estimated_time_to_regain_access: entry["estimated_time_to_regain_access"]
      }
    rescue JSON::ParserError
      nil
    end

    # COL-004: 한도 초과 시 복구까지 남은 분을 사용량 헤더에서 보강한다.
    def attach_regain_access(error)
      return unless error.is_a?(RateLimitError) && error.regain_access_in.nil? && @last_usage

      error.regain_access_in = @last_usage[:estimated_time_to_regain_access]
    end

    # 실패 상세 기록 — 연결 확인 실패의 원인(토큰·HTTP·타임아웃) 파악용(2026-12-16 운영 실측).
    # 오류 코드·예외 클래스명만 남기고 응답 body·토큰·accessToken·방문자 아이디는 남기지 않는다(SEC-004).
    def log_failure(method, path, status, detail)
      logger = defined?(Rails) ? Rails.logger : nil
      return unless logger

      text = "[Instagram::Client] #{method.to_s.upcase} /#{API_VERSION}/#{path} -> http_status=#{status} error=#{detail}"
      logger.warn(text)
    end

    def transient_message(error)
      "#{TransientError.name}: #{error.class.name}"
    end
  end
end
