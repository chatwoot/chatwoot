class AddSubdomainToAccounts < ActiveRecord::Migration[7.1]
  def change
    add_column :accounts, :subdomain, :string
    add_index :accounts, 'LOWER(subdomain)', unique: true, name: 'index_accounts_on_lower_subdomain'
  end
end
