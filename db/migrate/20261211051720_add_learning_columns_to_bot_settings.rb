# frozen_string_literal: true

# 봇 설정에 말투 학습 실행 상태 열 추가 — F3(PRD 11.2). 기존 tone_profile·learned_at은 그대로 쓴다.
class AddLearningColumnsToBotSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :bot_settings, :learning_state, :string
    add_column :bot_settings, :learning_started_at, :datetime
    add_column :bot_settings, :learning_error_code, :string
    add_column :bot_settings, :learning_error_message, :text
    add_column :bot_settings, :learning_post_count, :integer
  end
end
