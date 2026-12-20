class AddAccountIdLastActivityAtIndexToConversations < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    add_index :conversations, [:account_id, :last_activity_at],
              order: { last_activity_at: :desc },
              name: 'index_conversations_on_account_id_and_last_activity_at',
              algorithm: :concurrently
  end
end
