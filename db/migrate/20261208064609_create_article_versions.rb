class CreateArticleVersions < ActiveRecord::Migration[8.0]
  def change
    create_table :article_versions do |t|
      t.references :account, null: false, index: true
      t.references :article, null: false, index: false
      t.references :user, index: false
      t.string :title
      t.text :content
      t.timestamps
    end

    add_index :article_versions, [:article_id, :created_at]
  end
end
