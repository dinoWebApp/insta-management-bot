# 연결 도메인 테스트용 데이터 헬퍼. 픽스처 대신 테스트 안에서 만든다(암호화 컬럼 때문).
module ConnectionTestData
  FAKE_TOKEN_1 = "IGAAfake-token-0001"
  FAKE_TOKEN_2 = "IGAAfake-token-0002"
  ACCOUNT_ID = "17841400000000001"

  # 연결 1행을 만든다. 속성은 키워드 인자로 덮어쓴다.
  def create_connection!(**overrides)
    InstagramConnection.create!({
      instagram_account_id: ACCOUNT_ID, username: "tester", name: "테스터",
      followers_count: 1200, media_count: 34,
      access_token: FAKE_TOKEN_1, token_last4: "0001",
      token_issued_at: 2.days.ago, token_expires_at: 58.days.from_now,
      status: "active", connected_at: 2.days.ago
    }.merge(overrides))
  end

  # 봇을 켠다(1행 설정의 enabled를 true로)
  def enable_bot!
    BotSetting.current.update!(enabled: true)
  end

  def account_info(account_type: "BUSINESS")
    { "id" => ACCOUNT_ID, "username" => "tester", "name" => "테스터", "account_type" => account_type,
      "followers_count" => 1200, "media_count" => 34 }
  end

  # 외부 호출 없이 쓰는 가짜 Instagram 클라이언트(VerifyService 에 주입)
  class FakeInstagramClient
    attr_reader :last_usage, :calls

    def initialize(fail_with: nil, account_type: "BUSINESS", media: [ { "id" => "m1" } ], usage: { call_count: 12 })
      @fail_with = fail_with
      @account_type = account_type
      @media = media
      @last_usage = usage
      @calls = []
    end

    def account_info
      raise @fail_with if @fail_with

      @calls << :account_info
      { "id" => ConnectionTestData::ACCOUNT_ID, "username" => "tester", "name" => "테스터",
        "account_type" => @account_type, "followers_count" => 1200, "media_count" => 34 }
    end

    def media_list(account_id:, **_options)
      raise @fail_with if @fail_with

      @calls << :media_list
      { "data" => @media }
    end

    def comments(media_id:, **_options)
      raise @fail_with if @fail_with

      @calls << :comments
      { "data" => [ { "id" => "c1" } ] }
    end
  end
end

ActiveSupport::TestCase.include ConnectionTestData
