# frozen_string_literal: true

class CheckInstagramConnectionJob < ApplicationJob
  queue_as :default
  discard_on ActiveJob::DeserializationError

  # 하루 2회 주기 실행(PRD ACC-003)과 '지금 확인' 버튼이 쓴다. 서비스가 오류를 기록하므로 잡은 재시도하지 않는다.
  def perform
    connection = InstagramConnection.current
    return unless connection   # 연결 없음 — 할 일 없음(멱등)

    InstagramConnections::CheckConnectionService.new(connection: connection).call
  rescue ActiveRecord::RecordNotFound
    nil   # 확인 도중 연결이 해제되었다 — 할 일 없음(멱등)
  rescue StandardError => error
    Rails.error.report(error, handled: true, severity: :error)   # 기록 자체가 실패한 경우(DB 오류 등) — 다음 주기에 다시 시도한다
  end
end
