# frozen_string_literal: true

# 연결 정기 확인(ACC-003 — 하루 2회, '지금 확인' 버튼).
# 저장된 토큰으로 계정 조회가 지금도 되는지 확인하고 결과를 last_check_state(success/failed)에 기록한다(ACC-004).
# 서비스 밖으로 Instagram 오류를 던지지 않는다 — 잡은 재시도하지 않는다(10.3).
class InstagramConnections::CheckConnectionService
  BROKEN_CODE = "account_removed"
  BROKEN_MESSAGE = "토큰이 더는 이 인스타그램 계정을 포함하지 않습니다. 다시 연결해 주세요."

  def initialize(connection:, client: Instagram::Client.new(access_token: connection.access_token))
    @connection = connection
    @client = client
  end

  def call
    attempt!
    connection
  ensure
    connection.recompute_status!
  end

  private

  attr_reader :connection, :client

  def attempt!
    accounts = Array(client.assigned_accounts["data"])
    unless accounts.any? { |account| account["id"].to_s == connection.instagram_account_id.to_s }
      # 토큰이 이 계정을 더는 포함하지 않는다(앱 제거·포트폴리오 이동 등) — 연결이 끊긴 상태(ACC-005).
      record_check!(state: "failed", code: BROKEN_CODE, message: BROKEN_MESSAGE)
      return connection.mark_broken!(code: BROKEN_CODE, message: BROKEN_MESSAGE)
    end

    info = client.account_info(account_id: connection.instagram_account_id)
    connection.update!(
      username: info["username"], name: info["name"],
      followers_count: info["followers_count"], media_count: info["media_count"],
      last_error_code: nil, last_error_message: nil   # 확인에 성공했으므로 지난 오류를 지운다
    )
    connection.record_api_usage!(client.last_usage)
    record_check!(state: "success")
  rescue Instagram::InvalidTokenError, Instagram::AccountTypeError, Instagram::PermissionDeniedError => error
    # 토큰 무효·권한 부족 — 연결이 끊긴 상태(ACC-005). 봇은 mark_broken!의 상태 재판정에서 멈춘다.
    record_check!(state: "failed", code: error.code.to_s, message: "연결을 확인할 수 없습니다. 다시 연결해 주세요.")
    connection.mark_broken!(code: error.code, message: "토큰이 유효하지 않거나 권한이 없습니다. 다시 연결해 주세요.")
  rescue Instagram::AccountRestrictedError => error
    # 계정 제한(368) — 재시도 금지, 봇 자동 정지(RPL-010). 봇은 mark_broken!의 상태 재판정에서 멈춘다(ACC-005).
    record_check!(state: "failed", code: error.code.to_s, message: "인스타그램 계정이 제한되어 확인할 수 없습니다. 인스타그램에서 계정 상태를 확인해 주세요.")
    connection.mark_broken!(code: error.code, message: "인스타그램 계정이 제한되었습니다. 인스타그램에서 계정 상태를 확인한 뒤 다시 연결해 주세요.")
  rescue StandardError => error
    connection.reload   # 실패한 갱신의 변경분을 버린다(응답에 필드가 없어 검증에 걸린 경우 등). 연결이 지워졌으면 RecordNotFound로 끝난다 — 잡이 조용히 마감한다
    # 일시 오류·한도·계정 제한 외 기타·응답 형태가 예시와 다를 때(TypeError·URI::InvalidURIError·ActiveRecord::RecordInvalid 등)
    # — 서비스 밖으로 내보내지 않는다(10.3). 다음 검사(하루 2회)에 다시 시도한다.
    record_check!(state: "failed", code: (error.respond_to?(:code) ? error.code.to_s : nil),
                  message: "연결 확인에 실패했습니다. 다음 검사 때 다시 시도합니다.")
  end

  def record_check!(state:, code: nil, message: nil)
    connection.record_check!(state: state, code: code, message: message)
  end
end
