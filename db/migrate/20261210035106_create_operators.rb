class CreateOperators < ActiveRecord::Migration[8.1]
  def change
    create_table :operators do |t|
      t.string :login_id, null: false
      t.string :password_digest, null: false
      t.datetime :last_logged_in_at
      t.integer :singleton_key, null: false, default: 0
      t.timestamps
    end
    add_index :operators, :login_id, unique: true
    add_index :operators, :singleton_key, unique: true
  end
end
