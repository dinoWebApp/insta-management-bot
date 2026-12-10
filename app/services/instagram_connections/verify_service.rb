# frozen_string_literal: true

class InstagramConnections::VerifyService
  class NoAccount < StandardError; end         # 토큰이 인스타그램 계정을 가리키지 않음
  class NoMedia < StandardError; end           # 댓글 조회를 확인할 게시글이 없음

  def initialize(check:, client: Instagram::Client.new(access_token: check.access_token))
    @check = check
    @client = client
  end

  # ① 계정 정보 ② 게시글 목록 ③ 최근 게시글 댓글. 모두 통과해야 연결한다(ACC-002).
  def call
    return check if check.finished?   # 멱등 — 이미 끝난 검사는 다시 실행하지 않는다

    account_info = step(1) do
      # /me는 시스템 사용자다 — 토큰에 할당된 인스타그램 계정을 찾아 첫 번째 계정 정보를 조회한다(F2, 여러 계정이면 첫 번째).
      accounts = Array(client.assigned_accounts["data"])
      first = accounts.first
      raise NoAccount if first.nil? || first["id"].blank?
      client.account_info(account_id: first["id"])
    end
    return check unless account_info

    media = step(2) { client.media_list(account_id: account_info["id"], limit: 1) }
    return check unless media

    passed = step(3) do
      first_media = Array(media["data"]).first
      raise NoMedia unless first_media
      client.comments(media_id: first_media["id"], limit: 1)
    end
    return check unless passed

    check.reload   # 검사 중에 연결 해제 등으로 기록이 지워졌으면 RecordNotFound로 끝나고, 연결을 만들지 않는다
    connection = InstagramConnections::ConnectService.new(check: check, account_info: account_info).call
    connection.record_api_usage!(client.last_usage)
    check.pass!
    check
  end

  private

  attr_reader :check, :client

  # 단계를 실행한다. 성공하면 결과를 돌려주고, 실패하면 검사 기록을 갱신한 뒤 nil을 돌려준다.
  # 일시 오류(Instagram::TransientError)는 그대로 던진다 — 잡이 상한 있게 재시도한다.
  def step(number)
    result = yield
    check.pass_step!(number)
    result
  rescue Instagram::TransientError
    raise
  rescue Instagram::InvalidTokenError
    check.fail!(step_number: number, error_code: "invalid_token")
    nil
  rescue Instagram::AccountTypeError
    check.fail!(step_number: number, error_code: "account_type")
    nil
  rescue Instagram::PermissionDeniedError
    check.fail!(step_number: number, error_code: "permission_denied")
    nil
  rescue Instagram::RateLimitError
    check.fail!(step_number: number, error_code: "rate_limited")
    nil
  rescue Instagram::AccountRestrictedError
    check.fail!(step_number: number, error_code: "account_restricted")
    nil
  rescue NoAccount
    check.fail!(step_number: number, error_code: "no_account")
    nil
  rescue NoMedia
    check.fail!(step_number: number, error_code: "no_media")
    nil
  rescue Instagram::Error
    check.fail!(step_number: number, error_code: "temporary")
    nil
  end
end
