# frozen_string_literal: true

# 검사를 통과한 토큰으로 연결을 만들거나 교체한다(1행, ACC-001).
class InstagramConnections::ConnectService
  def initialize(check:, account_info:)
    @check = check
    @account_info = account_info
  end

  def call
    ActiveRecord::Base.transaction do
      # 검사 중 연결이 해제되어 기록이 지워졌으면 연결을 만들지 않는다(멱등)
      raise ActiveRecord::RecordNotFound unless InstagramConnectionCheck.where(id: check.id, state: "running").exists?

      connection = InstagramConnection.current || InstagramConnection.new
      connection.assign_attributes(
        instagram_account_id: account_info["id"], username: account_info["username"], name: account_info["name"],
        followers_count: account_info["followers_count"], media_count: account_info["media_count"],
        access_token: check.access_token, token_last4: check.token_last4,
        token_issued_at: Time.current, token_refreshed_at: nil,
        token_expires_at: InstagramConnection::ESTIMATED_TOKEN_LIFETIME.from_now,   # 발급 시각을 알 수 없어 상한으로 추정
        connected_at: Time.current, last_error_code: nil, last_error_message: nil,
        last_refresh_state: nil, last_refresh_attempted_at: nil,
        last_refresh_error_code: nil, last_refresh_error_message: nil
      )
      connection.status = connection.computed_status
      connection.save!
      check.update!(instagram_connection: connection)
      connection
    end
  end

  private

  attr_reader :check, :account_info
end
