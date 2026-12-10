# frozen_string_literal: true

# 장기 토큰 자동 갱신(ACC-003·ACC-004).
# 결과를 last_refresh_state(skipped/success/failed)에 기록하고 상태를 다시 판정한다.
# 서비스 밖으로 Instagram 오류를 던지지 않는다 — 잡은 재시도하지 않는다(10.3).
class InstagramConnections::RefreshTokenService
  def initialize(connection:)
    @connection = connection
  end

  def call
    if connection.expired?
      fail_expired!          # 만료된 토큰은 갱신할 수 없다 — 호출 없이 오류로 기록한다(ACC-003)
    elsif connection.refreshable?
      attempt!
    else
      record!(state: "skipped")   # 발급·갱신 후 24시간이 지나지 않았다(ACC-003)
    end
    connection
  ensure
    connection.recompute_status!
  end

  private

  attr_reader :connection

  def attempt!
    response = Instagram::Client.refresh_token(access_token: connection.access_token)
    new_token = response.fetch("access_token")
    expires_in = Integer(response.fetch("expires_in"))
    connection.access_token = new_token
    connection.token_last4 = new_token.last(4)
    connection.token_refreshed_at = Time.current
    connection.token_expires_at = expires_in.seconds.from_now
    connection.last_error_code = nil
    connection.last_error_message = nil
    connection.save!
    record!(state: "success")
  rescue Instagram::InvalidTokenError, Instagram::PermissionDeniedError => error
    # 토큰 무효·만료·권한 부족 — 연결이 끊긴 상태(ACC-005). 봇은 mark_broken!의 상태 재판정에서 멈춘다.
    record!(state: "failed", code: error.code.to_s, message: "토큰을 갱신할 수 없습니다. 다시 연결해 주세요.")
    connection.mark_broken!(code: error.code, message: "토큰이 유효하지 않거나 권한이 없습니다. 다시 연결해 주세요.")
  rescue Instagram::Error, KeyError, ArgumentError => error
    # 일시 오류·한도·계정 제한·기타 — 다음 주기(하루 2회)에 다시 시도한다. 재시도 상한은 주기 자체다(10.3).
    record!(state: "failed", code: (error.respond_to?(:code) ? error.code.to_s : nil),
            message: "토큰 갱신에 실패했습니다. 다음 검사 때 다시 시도합니다.")
  end

  def fail_expired!
    record!(state: "failed", message: "토큰이 만료되어 갱신할 수 없습니다. 다시 연결해 주세요.")
    connection.mark_broken!(code: "expired", message: "토큰이 만료되었습니다. 새 토큰으로 다시 연결해 주세요.")
  end

  # 갱신 결과를 연결에 기록한다.
  def record!(state:, code: nil, message: nil)
    connection.update!(last_refresh_state: state, last_refresh_attempted_at: Time.current,
                       last_refresh_error_code: code, last_refresh_error_message: message)
  end
end
