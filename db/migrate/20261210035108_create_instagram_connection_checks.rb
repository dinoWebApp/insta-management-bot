class CreateInstagramConnectionChecks < ActiveRecord::Migration[8.1]
  def change
    create_table :instagram_connection_checks do |t|
      t.references :instagram_connection, null: true, foreign_key: true
      t.string :state, null: false
      t.string :token_last4, null: false
      t.text :access_token
      t.string :step_account, null: false
      t.string :step_media, null: false
      t.string :step_comments, null: false
      t.integer :failed_step
      t.string :error_code
      t.text :error_message
      t.datetime :started_at
      t.datetime :finished_at
      t.timestamps
    end
  end
end
