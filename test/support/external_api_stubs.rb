# 외부 API 가짜 응답 헬퍼(PRD 12.6). 테스트에서 실제 호출을 대체할 때만 쓴다.
module ExternalApiStubs
  # Instagram API with Unified Login — 호스트 graph.facebook.com, 버전 v27.0 (PRD 10.1.1)
  INSTAGRAM_BASE_URL = "https://graph.facebook.com"
  Z_AI_ENDPOINT = "https://api.z.ai/api/paas/v4/chat/completions"

  # 예) stub_instagram(:get, "v27.0/me/assigned_instagram_accounts", json: { "data" => [] })
  # 클라이언트는 토큰·필드를 쿼리로 보내므로, 같은 경로면 쿼리가 붙어도 매칭되게 정규식으로 등록한다
  # (WebMock 4는 쿼리 없는 URL 문자열 스텁이 쿼리 있는 요청과 매칭되지 않는다).
  def stub_instagram(method, path, json:, status: 200, headers: {})
    pattern = %r{\A#{Regexp.escape("#{INSTAGRAM_BASE_URL}/#{path}")}(\?.*)?\z}
    WebMock.stub_request(method, pattern)
           .to_return(status: status, body: respond_body(json), headers: headers)
  end

  # 예) stub_z_ai(json: { "choices" => [{ "message" => { "content" => "{}" }, "finish_reason" => "stop" }] })
  def stub_z_ai(json:, status: 200)
    WebMock.stub_request(:post, Z_AI_ENDPOINT)
           .to_return(status: status, body: respond_body(json), headers: { "Content-Type" => "application/json" })
  end

  private

  def respond_body(json)
    json.is_a?(String) ? json : JSON.generate(json)
  end
end

ActiveSupport::TestCase.include ExternalApiStubs
