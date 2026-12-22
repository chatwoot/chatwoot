class CreateZbsTemplateDesigns < ActiveRecord::Migration[7.2]
  def change
    create_table :zbs_template_designs do |t|
      t.bigint :account_id, null: false, index: true
      t.bigint :inbox_id, null: false, index: true
      t.bigint :created_by_id
      t.string :name, null: false
      t.integer :template_type, null: false, default: 1
      t.integer :tag, null: false, default: 1
      t.jsonb :layout, null: false, default: {}
      t.jsonb :params, null: false, default: []
      t.text :note
      t.integer :status, null: false, default: 0
      t.string :zalo_template_id
      t.text :rejection_reason
      t.string :preview_url
      t.datetime :submitted_at
      t.timestamps
    end
    add_index :zbs_template_designs, [:inbox_id, :zalo_template_id], unique: true, where: 'zalo_template_id IS NOT NULL'
    add_foreign_key :zbs_template_designs, :inboxes, on_delete: :cascade
  end
end
