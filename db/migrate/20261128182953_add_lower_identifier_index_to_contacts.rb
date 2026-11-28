class AddLowerIdentifierIndexToContacts < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  INDEX_NAME = 'index_contacts_on_lower_identifier_account_id'.freeze

  def up
    # A failed CREATE INDEX CONCURRENTLY leaves an INVALID index behind, and if_not_exists alone would keep it on retry.
    remove_index :contacts, name: INDEX_NAME, algorithm: :concurrently if invalid_index?

    # Contact filters compare LOWER(identifier), which uniq_identifier_per_account_contact cannot serve.
    # Mirrors index_contacts_on_lower_email_account_id so identifier lookups do not scan every resolved contact.
    add_index :contacts, 'lower((identifier)::text), account_id',
              name: INDEX_NAME,
              algorithm: :concurrently,
              if_not_exists: true
  end

  def down
    remove_index :contacts, name: INDEX_NAME, algorithm: :concurrently, if_exists: true
  end

  private

  def invalid_index?
    select_value(<<~SQL.squish).present?
      SELECT 1 FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
      WHERE c.relname = #{connection.quote(INDEX_NAME)} AND NOT i.indisvalid
    SQL
  end
end
