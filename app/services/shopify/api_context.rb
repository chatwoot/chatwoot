class Shopify::ApiContext
  API_VERSION = ShopifyAPI::LATEST_SUPPORTED_ADMIN_VERSION
  class ConfigurationError < StandardError; end

  def self.admin_client(hook:, refresh: true)
    access_token = refresh ? Shopify::OfflineToken.new(hook: hook).access_token : hook.access_token
    setup!(custom_app: hook.shopify_custom_app)
    session = ShopifyAPI::Auth::Session.new(shop: hook.reference_id, access_token: access_token)
    ShopifyAPI::Clients::Graphql::Admin.new(session: session, api_version: API_VERSION)
  end

  def self.setup!(custom_app: nil)
    api_key = (custom_app ? custom_app.client_id : GlobalConfigService.load('SHOPIFY_CLIENT_ID', nil)).to_s
    api_secret_key = (custom_app ? custom_app.client_secret : GlobalConfigService.load('SHOPIFY_CLIENT_SECRET', nil)).to_s
    raise ConfigurationError, 'Shopify API credentials are unavailable' if api_key.blank? || api_secret_key.blank?

    ShopifyAPI::Context.setup(
      api_key: api_key,
      api_secret_key: api_secret_key,
      api_version: API_VERSION,
      scope: Shopify::IntegrationHelper::REQUIRED_SCOPES.join(','),
      is_embedded: true,
      is_private: false
    )
  end
end
