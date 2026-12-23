class AddVerifiedIdentifierToContactInboxes < ActiveRecord::Migration[8.0]
  def change
    add_column :contact_inboxes, :verified_identifier, :string, if_not_exists: true
  end
end
