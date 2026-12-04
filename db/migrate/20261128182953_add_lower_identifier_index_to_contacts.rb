class AddLowerIdentifierIndexToContacts < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  INDEX_NAME = 'index_contacts_on_lower_identifier_account_id'.freeze

  def up
    # Building over every contact, or waiting for running transactions, can take longer than the default statement timeout.
    without_statement_timeout do
      # A failed CREATE INDEX CONCURRENTLY leaves an INVALID index behind, and if_not_exists alone would keep it on retry.
      remove_index :contacts, name: INDEX_NAME, algorithm: :concurrently if invalid_index?

      # Contact filters compare LOWER(identifier), which uniq_identifier_per_account_contact cannot serve.
      # Mirrors index_contacts_on_lower_email_account_id so identifier lookups do not scan every resolved contact.
      add_index :contacts, 'lower((identifier)::text), account_id',
                name: INDEX_NAME,
                algorithm: :concurrently,
                if_not_exists: true
    end
  end

  def down
    without_statement_timeout do
      remove_index :contacts, name: INDEX_NAME, algorithm: :concurrently, if_exists: true
    end
  end

  private

  def invalid_index?
    index = connection.indexes(:contacts).find { |definition| definition.name == INDEX_NAME }
    index.present? && !index.valid?
  end

  # RESET would fall back to the server default rather than the timeout database.yml set on this connection.
  def without_statement_timeout
    previous_timeout = select_value('SHOW statement_timeout')
    execute 'SET statement_timeout = 0'
    yield
  ensure
    execute "SET statement_timeout = #{connection.quote(previous_timeout)}" if previous_timeout
  end
end
