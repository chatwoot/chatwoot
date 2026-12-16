class AddVisibilityToCannedResponses < ActiveRecord::Migration[8.0]
  def change
    add_column :canned_responses, :visibility, :integer, default: 0, null: false
    add_column :canned_responses, :created_by_id, :bigint
  end
end
