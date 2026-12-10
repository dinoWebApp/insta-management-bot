class ReworkInstagramConnectionTokenLifecycle < ActiveRecord::Migration[8.1]
  def up
    remove_column :instagram_connections, :token_refreshed_at
    remove_column :instagram_connections, :token_expires_at

    rename_column :instagram_connections, :last_refresh_state, :last_check_state
    rename_column :instagram_connections, :last_refresh_attempted_at, :last_check_attempted_at
    rename_column :instagram_connections, :last_refresh_error_code, :last_check_error_code
    rename_column :instagram_connections, :last_refresh_error_message, :last_check_error_message

    # 상태값 전환 — 갱신 개념이 사라져 '만료 임박'은 정상으로, '갱신 실패'는 '확인 실패'로 본다
    execute "UPDATE instagram_connections SET status = 'active' WHERE status = 'expiring'"
    execute "UPDATE instagram_connections SET status = 'check_failed' WHERE status = 'refresh_failed'"
  end

  def down
    rename_column :instagram_connections, :last_check_state, :last_refresh_state
    rename_column :instagram_connections, :last_check_attempted_at, :last_refresh_attempted_at
    rename_column :instagram_connections, :last_check_error_code, :last_refresh_error_code
    rename_column :instagram_connections, :last_check_error_message, :last_refresh_error_message

    execute "UPDATE instagram_connections SET status = 'refresh_failed' WHERE status = 'check_failed'"

    add_column :instagram_connections, :token_refreshed_at, :datetime
    add_column :instagram_connections, :token_expires_at, :datetime
    # 만료 시각을 알 수 없었으므로 연결 시각 + 60일(옛 추정 상한)로 되돌린다
    execute "UPDATE instagram_connections SET token_expires_at = datetime(connected_at, '+60 days')"
    change_column_null :instagram_connections, :token_expires_at, false
  end
end
