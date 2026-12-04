class Webhooks::ShopifyController < ActionController::API
  COMPLIANCE_TOPICS = %w[customers/data_request customers/redact shop/redact].freeze
  MANDATORY_CLEANUP_TOPICS = (COMPLIANCE_TOPICS + %w[app/uninstalled]).freeze
  class CleanupIncomplete < StandardError; end

  before_action :ensure_shopify_enabled, unless: :mandatory_cleanup_event?
  before_action :verify_hmac!
  before_action :verify_custom_app_shop!
  around_action :with_installation_transaction, only: :events

  def events
    case request.headers['X-Shopify-Topic']
    when 'app/uninstalled'
      handle_app_uninstalled
    when 'shop/redact'
      handle_shop_redact
    end

    head :ok
  end

  private

  def with_installation_transaction(&)
    ActiveRecord::Base.transaction(&)
  end

  def ensure_shopify_enabled
    head :not_found unless Shopify::FeatureGate.enabled?
  end

  def mandatory_cleanup_event?
    MANDATORY_CLEANUP_TOPICS.include?(request.headers['X-Shopify-Topic'])
  end

  def verify_hmac!
    secret = custom_app ? custom_app.client_secret : GlobalConfigService.load('SHOPIFY_CLIENT_SECRET', nil)
    return head :unauthorized if secret.blank?

    data = request.body.read
    request.body.rewind

    hmac_header = request.headers['X-Shopify-Hmac-SHA256']
    return head :unauthorized if hmac_header.blank?

    computed = Base64.strict_encode64(OpenSSL::HMAC.digest('SHA256', secret, data))
    return head :unauthorized unless ActiveSupport::SecurityUtils.secure_compare(computed, hmac_header)
  end

  def verify_custom_app_shop!
    return unless custom_app

    shop = payload[:shop_domain] || payload[:myshopify_domain] || request.headers['X-Shopify-Shop-Domain']
    head :unauthorized unless Shopify::ShopDomain.normalize(shop) == custom_app.shop_domain
  end

  def handle_shop_redact
    custom_app&.invalidate_authorizations!
    Shopify::PendingInstallation.invalidate_shop!(shop: payload[:shop_domain]) unless custom_app
    hooks = shopify_hooks(payload[:shop_domain])
    hooks.find_each do |hook|
      Shopify::UninstallationService.new(hook: hook, occurred_at: webhook_triggered_at, delete_hook: true).perform
    end
    raise CleanupIncomplete, 'Shopify shop redaction is incomplete' if hooks.any? { |hook| redaction_required?(hook) }
  end

  def handle_app_uninstalled
    custom_app&.invalidate_authorizations!
    Shopify::PendingInstallation.invalidate_shop!(shop: payload[:myshopify_domain]) unless custom_app
    shopify_hooks(payload[:myshopify_domain]).find_each do |hook|
      Shopify::UninstallationService.new(hook: hook, occurred_at: webhook_triggered_at).perform
    end
  end

  def payload
    @payload ||= begin
      parsed = JSON.parse(request.raw_post)
      parsed.is_a?(Hash) ? parsed.with_indifferent_access : ActiveSupport::HashWithIndifferentAccess.new
    rescue JSON::ParserError
      ActiveSupport::HashWithIndifferentAccess.new
    end
  end

  def webhook_triggered_at
    @webhook_triggered_at ||= Time.iso8601(request.headers.fetch('X-Shopify-Triggered-At'))
  end

  def redaction_required?(hook)
    connected_at = hook.settings['connected_at']
    connected_at.blank? || Time.iso8601(connected_at) <= webhook_triggered_at
  end

  def custom_app
    account_id = request.path_parameters[:account_id]
    return if account_id.blank?

    @custom_app ||= Shopify::CustomApp.find_by!(account_id: account_id)
  end

  def shopify_hooks(shop_domain)
    normalized_domain = Shopify::ShopDomain.normalize(shop_domain)
    return Integrations::Hook.none unless Shopify::ShopDomain.valid?(normalized_domain)

    hooks = Integrations::Hook.where(app_id: 'shopify', reference_id: normalized_domain)
    return hooks.where(account_id: custom_app.account_id).with_shopify_custom_app_id(custom_app.id) if custom_app

    hooks.with_shopify_custom_app_id(nil)
  end
end
