class CreateReciprocalVisits < ActiveRecord::Migration[8.1]
  def change
    create_table :reciprocal_visits do |t|
      t.string :username, null: false
      t.datetime :reciprocated_at, null: false

      t.timestamps
    end
    add_index :reciprocal_visits, :username, unique: true
  end
end
