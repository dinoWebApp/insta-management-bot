# frozen_string_literal: true

class RefreshInstagramTokenJob < ApplicationJob
  queue_as :default
  discard_on ActiveJob::DeserializationError

  # 하루 2회 주기 실행(PRD ACC-003). 서비스가 오류를 기록하므로 잡은 재시도하지 않는다.
  def perform
    connection = InstagramConnection.current
    return unless connection   # 연결 없음 — 할 일 없음(멱등)

    InstagramConnections::RefreshTokenService.new(connection: connection).call
  end
end
