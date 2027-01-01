class RepairCaptainResponseEmbeddingStorage < ActiveRecord::Migration[8.0]
  # StoreCaptainResponseEmbeddingsInRow never ran on installations created after it was added: they load schema.rb,
  # which did not record the storage, and Rails marks the earlier migrations as done.
  def up
    return if column_stored_in_row?(:captain_assistant_responses, :embedding)

    # The change needs an ACCESS EXCLUSIVE lock. Do not queue behind a long query and block FAQ searches.
    execute "SET LOCAL lock_timeout = '5s'"
    store_column_in_row(:captain_assistant_responses, :embedding)
  end

  # StoreCaptainResponseEmbeddingsInRow owns this setting and restores the old storage when it is rolled back.
  def down; end
end
