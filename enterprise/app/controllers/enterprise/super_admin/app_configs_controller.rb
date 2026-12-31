module Enterprise::SuperAdmin::AppConfigsController
  SHOPIFY_APP_HANDLE_CONFIG = {
    'display_title' => 'Shopify App Handle',
    'description' => 'The app handle used in Shopify Admin App Pricing URLs',
    'locked' => false
  }.freeze
  # Enterprise settings added to pages that already exist in the community edition.
  ADDITIONAL_CONFIGS = {
    'general' => %w[DEVICE_VERIFICATION_ENABLED DEVICE_VERIFICATION_EXEMPT_EMAILS],
    'shopify' => %w[SHOPIFY_APP_HANDLE]
  }.freeze

  def show
    super
    @installation_configs['SHOPIFY_APP_HANDLE'] = SHOPIFY_APP_HANDLE_CONFIG
  end

  private

  def allowed_configs
    return super if ChatwootHub.pricing_plan == 'community'

    @allowed_configs = case @config
                       when 'custom_branding'
                         custom_branding_options
                       when 'internal'
                         internal_config_options
                       when 'captain'
                         captain_config_options
                       when 'saml'
                         saml_config_options
                       else
                         super + ADDITIONAL_CONFIGS.fetch(@config, [])
                       end
  end

  def shopify_partner_config_errors
    errors = super
    app_handle = params.dig('app_config', 'SHOPIFY_APP_HANDLE')
    return errors if @config != 'shopify' || app_handle.blank?
    return errors if app_handle.match?(Enterprise::Billing::ShopifyAppPricingUrl::APP_HANDLE_FORMAT)

    errors + ['SHOPIFY_APP_HANDLE must contain only lowercase letters, numbers, and hyphens']
  end

  def custom_branding_options
    %w[
      LOGO_THUMBNAIL
      LOGO
      LOGO_DARK
      BRAND_NAME
      INSTALLATION_NAME
      BRAND_URL
      WIDGET_BRAND_URL
      TERMS_URL
      PRIVACY_URL
      DISPLAY_MANIFEST
    ]
  end

  def internal_config_options
    %w[CHATWOOT_INBOX_TOKEN CHATWOOT_INBOX_HMAC_KEY CLOUD_ANALYTICS_TOKEN CLEARBIT_API_KEY CONTEXT_DEV_API_KEY DASHBOARD_SCRIPTS
       INACTIVE_WHATSAPP_NUMBERS SKIP_INCOMING_BCC_PROCESSING CAPTAIN_CLOUD_PLAN_LIMITS MARKETING_CONVERSION_TRACKING_CONFIG
       ACCOUNT_SECURITY_NOTIFICATION_WEBHOOK_URL CHATWOOT_INSTANCE_ADMIN_EMAIL OG_IMAGE_CDN_URL OG_IMAGE_CLIENT_REF CLOUDFLARE_API_KEY
       CLOUDFLARE_ZONE_ID BLOCKED_EMAIL_DOMAINS OTEL_PROVIDER LANGFUSE_PUBLIC_KEY LANGFUSE_SECRET_KEY LANGFUSE_BASE_URL
       CAPTAIN_TOOLS_GITHUB_TOKEN CHATWOOT_DPA_SIGNING_URL BILLING_HELP CHATWOOT_CLOUD_TRIAL_ENABLED]
  end

  def captain_config_options
    %w[
      CAPTAIN_OPEN_AI_API_KEY
      CAPTAIN_OPEN_AI_MODEL
      CAPTAIN_OPEN_AI_ENDPOINT
      CAPTAIN_TOOLS_MANIFEST_ENABLED
      CAPTAIN_TOOLS_CATALOG_URL
      CAPTAIN_CHATWOOT_DOCS_URL
      CAPTAIN_EMBEDDING_MODEL
      CAPTAIN_FIRECRAWL_API_KEY
      CAPTAIN_OPENROUTER_API_KEY
      CAPTAIN_OPENROUTER_DECISION_MODEL_ENDPOINT
    ]
  end

  def saml_config_options
    %w[ENABLE_SAML_SSO_LOGIN]
  end
end
