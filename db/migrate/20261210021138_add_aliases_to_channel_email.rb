class AddAliasesToChannelEmail < ActiveRecord::Migration[8.0]
  def change
    add_column :channel_email, :aliases, :jsonb, default: [], null: false
  end
end
