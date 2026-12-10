class CreateInstagramConnections < ActiveRecord::Migration[8.1]
  def change
    create_table :instagram_connections do |t|
      t.integer :singleton_key, null: false, default: 0
      t.string :instagram_account_id, null: false
      t.string :username, null: false
      t.string :name
      t.integer :followers_count
      t.integer :media_count
      t.text :access_token, null: false
      t.string :token_last4, null: false
      t.datetime :token_issued_at, null: false
      t.datetime :token_refreshed_at
      t.datetime :token_expires_at, null: false
      t.string :status, null: false
      t.datetime :connected_at, null: false
      t.string :last_error_code
      t.text :last_error_message
      t.string :last_refresh_state
      t.datetime :last_refresh_attempted_at
      t.string :last_refresh_error_code
      t.text :last_refresh_error_message
      t.integer :api_usage_percent
      t.datetime :api_usage_checked_at
      t.timestamps
    end
    add_index :instagram_connections, :singleton_key, unique: true
    add_index :instagram_connections, :instagram_account_id, unique: true
  end
end
