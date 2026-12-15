class AddActiveAccountIndexToDataExports < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    add_index :data_exports, [:account_id, :id], where: 'status IN (0, 1)', name: 'index_active_data_exports_on_account_and_id',
                                                 algorithm: :concurrently
  end
end
