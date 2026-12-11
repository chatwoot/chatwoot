class AddStoresToCaptainCustomTools < ActiveRecord::Migration[8.0]
  def change
    add_column :captain_custom_tools, :stores, :jsonb, default: {}, null: false
  end
end
