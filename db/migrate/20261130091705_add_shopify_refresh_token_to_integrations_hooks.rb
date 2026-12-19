class AddShopifyRefreshTokenToIntegrationsHooks < ActiveRecord::Migration[8.0]
  def change
    add_column :integrations_hooks, :shopify_refresh_token, :text
  end
end
