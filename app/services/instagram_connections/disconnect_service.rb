# frozen_string_literal: true

# 연결 해제: 봇을 멈추고 토큰을 지운다(F2). 이미 수집한 댓글·답글은 다른 표라 보존된다(ACC-006).
class InstagramConnections::DisconnectService
  def initialize(connection:)
    @connection = connection
  end

  def call
    BotSetting.current.stop!              # 연결 없이는 봇을 돌릴 수 없다 — 먼저 멈춘다(ACC-005)
    ActiveRecord::Base.transaction do
      connection.destroy!                   # 연결 행(토큰)과 이 연결에 묶인 검사 기록을 지운다
      InstagramConnectionCheck.destroy_all  # 남은 검사 기록(실패·진행 중)도 지운다 — 진행 중이던 검사는 잡이 건너뛴다(멱등)
    end
    true
  end

  private

  attr_reader :connection
end
