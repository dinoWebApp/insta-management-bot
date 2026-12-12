class AddGenerateBacklogRepliesToBotSettings < ActiveRecord::Migration[8.1]
  def change
    # GEN-001·002 조건부 예외 — 봇 꺼짐 기간·유효 시간 밖(사용 전 포함) 댓글도 답장 생성한다(설정 스위치, 기본 끔)
    add_column :bot_settings, :generate_backlog_replies, :boolean, default: false, null: false
  end
end
