class EnableLastMessageSortForExistingCloudAccounts < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def up
    return unless ChatwootApp.chatwoot_cloud?

    Account.not_feature_last_message_sort.in_batches(of: 1_000) do |batch|
      # Update only this bit and release the account locks after each batch.
      batch.update_all(Account.set_flag_sql(:feature_last_message_sort, true)) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def down
    # Keep account preferences, including accounts enabled before this migration.
  end
end
