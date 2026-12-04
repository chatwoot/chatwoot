class CreateYearInReviews < ActiveRecord::Migration[8.0]
  def change
    create_table :year_in_reviews do |t|
      t.references :account_user, null: false, index: false
      t.integer :year, null: false
      t.jsonb :data, null: false, default: {}
      t.timestamps
    end
    add_index :year_in_reviews, [:account_user_id, :year], unique: true
  end
end
