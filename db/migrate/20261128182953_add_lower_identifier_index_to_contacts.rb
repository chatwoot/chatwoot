class AddLowerIdentifierIndexToContacts < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    # Contact filters compare LOWER(identifier), which uniq_identifier_per_account_contact cannot serve.
    # Mirrors index_contacts_on_lower_email_account_id so identifier lookups do not scan every resolved contact.
    add_index :contacts, 'lower((identifier)::text), account_id',
              name: 'index_contacts_on_lower_identifier_account_id',
              algorithm: :concurrently,
              if_not_exists: true
  end
end
