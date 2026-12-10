# 연결 도메인 테스트용 데이터 헬퍼. 픽스처 대신 테스트 안에서 만든다(암호화 컬럼 때문).
module ConnectionTestData
  FAKE_TOKEN_1 = "IGAAfake-token-0001"
  FAKE_TOKEN_2 = "IGAAfake-token-0002"
  ACCOUNT_ID = "17841400000000001"

  # 연결 1행을 만든다. 속성은 키워드 인자로 덮어쓴다. 기본 상태는 active, 확인·오류 이력은 없다.
  def create_connection!(**overrides)
    InstagramConnection.create!({
      instagram_account_id: ACCOUNT_ID, username: "tester", name: "테스터",
      followers_count: 1200, media_count: 34,
      access_token: FAKE_TOKEN_1, token_last4: "0001",
      token_issued_at: 2.days.ago,
      status: "active", connected_at: 2.days.ago
    }.merge(overrides))
  end

  # 봇을 켠다(1행 설정의 enabled를 true로)
  def enable_bot!
    BotSetting.current.update!(enabled: true)
  end

  module_function

  # Unified Login 계정 정보 응답 형태 — 계정 유형 필드는 없다(10.1.1).
  def account_info(id: ACCOUNT_ID)
    { "id" => id, "username" => "tester", "name" => "테스터",
      "followers_count" => 1200, "media_count" => 34 }
  end

  # assigned_accounts 응답 형태의 가짜
  def assigned_accounts(ids: [ ACCOUNT_ID ])
    { "data" => ids.map { |id| { "id" => id, "username" => "tester" } } }
  end

  # 외부 호출 없이 쓰는 가짜 Instagram 클라이언트(연결 서비스에 주입).
  # fail_with: 던질 오류 / fail_on: 실패를 일으킬 호출 심볼(지정 없으면 첫 호출에서 실패).
  class FakeInstagramClient
    extend ConnectionTestData   # account_info·assigned_accounts 응답 빌더 재사용

    attr_reader :last_usage, :calls

    def initialize(accounts: nil, fail_with: nil, fail_on: nil,
                   media: [ { "id" => "m1" } ], usage: { call_count: 12 })
      @accounts = accounts || [ { "id" => ConnectionTestData::ACCOUNT_ID, "username" => "tester" } ]
      @fail_with = fail_with
      @fail_on = fail_on
      @media = media
      @last_usage = usage
      @calls = []
    end

    def assigned_accounts(**_options)
      respond(:assigned_accounts)
      { "data" => @accounts }
    end

    def account_info(account_id:, **_options)
      respond(:account_info)
      info = ConnectionTestData.account_info(id: account_id.to_s)
      account = @accounts.find { |entry| entry["id"].to_s == account_id.to_s }
      info["username"] = account["username"] if account
      info
    end

    def media_list(account_id:, **_options)
      respond(:media_list)
      { "data" => @media }
    end

    def comments(media_id:, **_options)
      respond(:comments)
      { "data" => [ { "id" => "c1" } ] }
    end

    private

    def respond(name)
      @calls << name
      return unless @fail_with && (@fail_on.nil? || @fail_on == name)

      error = @fail_with
      @fail_with = nil   # 한 번만 실패한다
      raise error
    end
  end
end

ActiveSupport::TestCase.include ConnectionTestData
