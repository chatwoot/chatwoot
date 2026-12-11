class AddGuardsToCaptainCustomTools < ActiveRecord::Migration[8.0]
  def change
    add_column :captain_custom_tools, :guards, :jsonb, default: {}, null: false
  end
end
