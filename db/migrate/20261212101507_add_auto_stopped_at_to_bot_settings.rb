class AddAutoStoppedAtToBotSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :bot_settings, :auto_stopped_at, :datetime
  end
end
