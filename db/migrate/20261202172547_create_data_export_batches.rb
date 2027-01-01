class CreateDataExportBatches < ActiveRecord::Migration[8.0]
  def change
    create_table :data_export_batches do |t|
      t.references :data_export, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :run_id, null: false
      t.integer :group_position, null: false
      t.integer :page_position, null: false
      t.bigint :conversation_ids, array: true
      t.jsonb :start_cursor
      t.string :storage_prefix
      t.datetime :completed_at
      t.timestamps

      t.index [:data_export_id, :run_id, :group_position, :page_position], unique: true, name: 'index_data_export_batches_on_run_and_position'
    end
  end
end
