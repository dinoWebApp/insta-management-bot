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

  # === 게시글 발행(F10) 스텁 — B웨이브 ===

  # 자식 컨테이너 생성(POST /{계정ID}/media). ids를 호출 순서대로 응답한다(마지막 id 반복).
  # 캐러셀 컨테이너 스텁은 body에 media_type을 요구하므로 이 스텁과 충돌하지 않는다.
  def stub_instagram_media_container(account_id:, ids:)
    stub = stub_instagram(:post, "v27.0/#{account_id}/media", json: { "id" => ids.first })
    ids.drop(1).each { |id| stub.to_return(status: 200, body: respond_body({ "id" => id })) }
    stub
  end

  # 캐러셀 컨테이너 생성 — 쿼리의 media_type=CAROUSEL로 자식 컨테이너 요청과 구분한다
  # (클라이언트는 발행 파라미터를 쿼리로 보낸다 — 토큰은 쿼리 전용, 본문은 JSON 전용).
  def stub_instagram_carousel_container(account_id:, id:)
    WebMock.stub_request(:post, %r{\A#{Regexp.escape("#{INSTAGRAM_BASE_URL}/v27.0/#{account_id}/media")}(\?.*)?\z})
           .with(query: hash_including("media_type" => "CAROUSEL"))
           .to_return(status: 200, body: respond_body({ "id" => id }))
  end

  # 컨테이너 상태 폴링(GET /{컨테이너ID}?fields=status_code). codes를 순서대로 응답한다.
  def stub_instagram_media_status(creation_id:, codes:)
    stub = stub_instagram(:get, "v27.0/#{creation_id}", json: { "status_code" => codes.first })
    codes.drop(1).each do |code|
      stub.to_return(status: 200, body: respond_body({ "status_code" => code }))
    end
    stub
  end

  # media_publish(POST /{계정ID}/media_publish).
  def stub_instagram_media_publish(account_id:, id: "media-1")
    stub_instagram(:post, "v27.0/#{account_id}/media_publish", json: { "id" => id })
  end

  # 발행 경로 오류 응답 — code로 오류 계층 분류를 유도한다(PRD 10.1.1).
  # path에 "media_publish"를 넣으면 발행 단계 오류, 기본은 컨테이너 생성 단계 오류.
  def stub_instagram_publish_error(account_id:, code:, path: "v27.0/#{account_id}/media", status: 400,
                                   message: "error")
    stub_instagram(:post, path,
                   json: { "error" => { "message" => message, "code" => code, "type" => "OAuthException" } },
                   status: status)
  end

  private

  def respond_body(json)
    json.is_a?(String) ? json : JSON.generate(json)
  end
end

ActiveSupport::TestCase.include ExternalApiStubs
