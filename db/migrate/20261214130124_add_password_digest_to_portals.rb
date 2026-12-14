class AddPasswordDigestToPortals < ActiveRecord::Migration[8.0]
  def change
    add_column :portals, :password_digest, :string
  end
end
