# frozen_string_literal: true

# 수집 상태(1행) — F4(PRD 8.3·11.2). 멈춤(COL-004)·지연(COL-005) 판정 재료를 기록한다.
class CreateCollectionStates < ActiveRecord::Migration[8.1]
  def change
    create_table :collection_states do |t|
      t.integer :singleton_key, null: false, default: 0
      t.datetime :last_attempt_at
      t.datetime :last_success_at
      t.datetime :locked_at
      t.datetime :paused_until
      t.string :pause_reason
      t.text :pause_message
      t.integer :consecutive_failures, null: false, default: 0
      t.string :last_error_code
      t.text :last_error_message

      t.timestamps
    end
    add_index :collection_states, :singleton_key, unique: true
  end
end
