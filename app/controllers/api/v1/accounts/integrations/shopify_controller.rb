class Api::V1::Accounts::Integrations::ShopifyController < Api::V1::Accounts::Integrations::BaseController
  include Shopify::IntegrationHelper
  before_action :ensure_shopify_enabled
  before_action :fetch_hook, except: [:auth, :complete_install]
  before_action :check_authorization, only: [:auth, :complete_install, :destroy]
  before_action :validate_contact, only: [:orders]

  def auth
    shop_domain = params[:shop_domain]
    unless shop_domain.is_a?(String) && Shopify::ShopDomain.valid?(shop_domain)
      return render json: { error: 'Invalid Shopify shop domain' }, status: :unprocessable_entity
    end

    return authorize_custom_app(shop_domain) if Shopify::FeatureGate.custom_apps_enabled?(account: Current.account)

    state = generate_shopify_token(Current.account.id)
    raise 'Shopify OAuth is not configured' if client_id.blank? || state.blank?

    oauth_client = OAuth2::Client.new(client_id, client_secret,
                                      site: "https://#{Shopify::ShopDomain.normalize(shop_domain)}",
                                      authorize_url: '/admin/oauth/authorize')
    render json: { redirect_url: oauth_client.auth_code.authorize_url(
      redirect_uri: "#{ENV.fetch('FRONTEND_URL', '')}/shopify/callback",
      scope: REQUIRED_SCOPES.join(','), state: state
    ) }
  end

  def orders
    render json: { orders: Shopify::OrderLookup.new(hook: @hook, contact: contact).perform }
  rescue Shopify::OrderLookup::ProviderError, Shopify::OfflineToken::Error, ShopifyAPI::Errors::HttpResponseError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def complete_install
    pending_installation = Shopify::PendingInstallation.claim(
      token: params[:pending_install_token]
    )
    Shopify::InstallationService.new(account: Current.account, pending_installation: pending_installation).perform
    head :ok
  rescue Shopify::PendingInstallation::AlreadyClaimed => e
    pending_installation&.release!
    render json: { error: e.message }, status: :conflict
  rescue Shopify::PendingInstallation::CommitOutcomeUnknown
    raise
  rescue Shopify::PendingInstallation::Error => e
    pending_installation&.release!
    render json: { error: e.message }, status: :unprocessable_entity
  rescue StandardError
    pending_installation&.release!
    raise
  end

  def destroy
    widget = shopify_widget_for_disconnect
    Current.account.with_lock do
      destroy_integration_hook!(widget: widget)
      Current.account.shopify_custom_app&.destroy!
    end
    head :ok
  rescue StandardError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  def authorize_custom_app(shop_domain)
    custom_app = Current.account.shopify_custom_app
    return head :not_found unless custom_app&.enabled?

    unless Shopify::ShopDomain.normalize(shop_domain) == custom_app.shop_domain
      return render json: { error: 'This account is configured for a different Shopify store' }, status: :unprocessable_entity
    end
    if Current.account.internal_attributes['billing_provider'] == 'shopify'
      return render json: { error: 'Shopify billing cannot use a custom app' }, status: :unprocessable_entity
    end

    render json: { redirect_url: custom_app.install_url }
  end

  def ensure_shopify_enabled
    head :not_found unless Shopify::FeatureGate.available?(account: Current.account)
  end

  def contact
    @contact ||= Current.account.contacts.find_by(id: params[:contact_id])
  end

  def fetch_hook
    hooks = Integrations::Hook.where(account: Current.account, app_id: 'shopify')
    hooks = hooks.enabled if action_name == 'orders'
    @hook = hooks.first!
  end

  def validate_contact
    return unless contact.blank? || (contact.email.blank? && contact.phone_number.blank?)

    render json: { error: 'Contact information missing' },
           status: :unprocessable_entity
  end
end
