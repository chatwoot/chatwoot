class Integrations::App
  include Linear::IntegrationHelper
  attr_accessor :params

  def initialize(params)
    @params = params
  end

  def id
    params[:id]
  end

  def name
    I18n.t("integration_apps.#{params[:i18n_key]}.name")
  end

  def description
    I18n.t("integration_apps.#{params[:i18n_key]}.description")
  end

  def short_description
    I18n.t("integration_apps.#{params[:i18n_key]}.short_description")
  end

  def logo
    params[:logo]
  end

  def fields
    params[:fields]
  end

  def visible_properties
    Array(params[:visible_properties]).map(&:to_s)
  end

  # There is no way to get the account_id from the linear callback
  # so we are using the generate_linear_token method to generate a token and encode it in the state parameter
  def encode_state
    generate_linear_token(Current.account.id)
  end

  def action
    case params[:id]
    when 'slack'
      nil
    when 'linear'
      build_linear_action
    when 'shopify'
      return unless Shopify::FeatureGate.enabled?(account: Current.account)

      GlobalConfigService.load('SHOPIFY_APP_STORE_URL', nil)
    else
      params[:action]
    end
  end

  def active?(account)
    checker = {
      'stripe' => :stripe_enabled?,
      'slack' => :slack_enabled?,
      'linear' => :linear_enabled?,
      'shopify' => :shopify_enabled?,
      'woocommerce' => :woocommerce_enabled?,
      'leadsquared' => :leadsquared_enabled?,
      'notion' => :notion_enabled?
    }[params[:id]]

    return true if checker.blank?

    send(checker, account)
  end

  def build_linear_action
    app_id = GlobalConfigService.load('LINEAR_CLIENT_ID', nil)
    [
      "#{params[:action]}?response_type=code",
      "client_id=#{app_id}",
      "redirect_uri=#{self.class.linear_integration_url}",
      "state=#{encode_state}",
      'scope=read,write',
      'prompt=consent',
      'actor=app'
    ].join('&')
  end

  def enabled?(account)
    case params[:id]
    when 'webhook'
      account.webhooks.exists?
    when 'dashboard_apps'
      account.dashboard_apps.exists?
    when 'shopify', 'stripe', 'woocommerce'
      account.hooks.exists?(app_id: id, status: :enabled)
    else
      account.hooks.exists?(app_id: id)
    end
  end

  def hooks
    Current.account.hooks.where(app_id: id)
  end

  def self.slack_integration_url
    "#{ENV.fetch('FRONTEND_URL', nil)}/app/accounts/#{Current.account.id}/settings/integrations/slack"
  end

  def self.linear_integration_url
    "#{ENV.fetch('FRONTEND_URL', nil)}/linear/callback"
  end

  class << self
    def apps
      Hashie::Mash.new(APPS_CONFIG)
    end

    def all
      apps.values.each_with_object([]) do |app, result|
        result << new(app)
      end
    end

    def find(params)
      all.detect { |app| app.id == params[:id] }
    end
  end

  private

  def stripe_enabled?(account)
    account.feature_enabled?('stripe_integration') && Integrations::Stripe::Oauth.configured?
  end

  def slack_enabled?(_account)
    GlobalConfigService.load('SLACK_CLIENT_SECRET', nil).present?
  end

  def leadsquared_enabled?(account)
    account.feature_enabled?('crm_integration')
  end

  def linear_enabled?(account)
    account.feature_enabled?('linear_integration') && GlobalConfigService.load('LINEAR_CLIENT_ID', nil).present?
  end

  def shopify_enabled?(account)
    Shopify::FeatureGate.custom_apps_enabled?(account: account) ||
      (Shopify::FeatureGate.enabled?(account: account) && GlobalConfigService.load('SHOPIFY_CLIENT_ID', nil).present?)
  end

  def notion_enabled?(account)
    account.feature_enabled?('notion_integration') && GlobalConfigService.load('NOTION_CLIENT_ID', nil).present?
  end

  def woocommerce_enabled?(account)
    WooCommerce::FeatureGate.enabled?(account: account)
  end
end
