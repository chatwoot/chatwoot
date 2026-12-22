class DashboardController < ActionController::Base
  include SwitchLocale
  include PortalHomeData

  GLOBAL_CONFIG_KEYS = %w[
    LOGO
    LOGO_DARK
    LOGO_THUMBNAIL
    INSTALLATION_NAME
    WIDGET_BRAND_URL
    TERMS_URL
    BRAND_URL
    BRAND_NAME
    PRIVACY_URL
    DISPLAY_MANIFEST
    CREATE_NEW_ACCOUNT_FROM_DASHBOARD
    API_CHANNEL_NAME
    API_CHANNEL_THUMBNAIL
    DIRECT_UPLOADS_ENABLED
    MAXIMUM_FILE_UPLOAD_SIZE
    HCAPTCHA_SITE_KEY
    LOGOUT_REDIRECT_LINK
    DISABLE_USER_PROFILE_UPDATE
    DISABLE_META_INBOX_CREATION
    DISABLE_META_MESSAGE_SENDING
    DEPLOYMENT_ENV
  ].freeze

  before_action :set_tenant_branding_profile
  before_action :ensure_tenant_branding_enabled
  before_action :enforce_tenant_branding_dashboard_account
  before_action :set_application_pack
  before_action :set_global_config
  before_action :set_dashboard_scripts
  around_action :switch_locale
  before_action :ensure_installation_onboarding, only: [:index]
  before_action :render_hc_if_custom_domain, only: [:index]
  before_action :ensure_html_format
  layout 'vueapp'

  def index; end

  private

  def ensure_html_format
    render json: { error: 'Please use API routes instead of dashboard routes for JSON requests' }, status: :not_acceptable if request.format.json?
  end

  def set_global_config
    @global_config = GlobalConfig.get(*GLOBAL_CONFIG_KEYS).merge(app_config).merge(tenant_branding_config)
  end

  def set_tenant_branding_profile
    @tenant_branding_profile = TenantBranding::ProfileResolver.resolve(request.host)
  end

  def ensure_tenant_branding_enabled
    return unless @tenant_branding_profile && !@tenant_branding_profile.enabled?

    head :not_found
  end

  def enforce_tenant_branding_dashboard_account
    return unless @tenant_branding_profile

    requested_account_id = params[:account_id].presence || params[:params].to_s[%r{\Aaccounts/(\d+)}, 1]
    return if requested_account_id.blank? || requested_account_id.to_i == @tenant_branding_profile.account_id

    head :not_found
  end

  def tenant_branding_config
    return {} unless @tenant_branding_profile

    {
      'INSTALLATION_NAME' => @tenant_branding_profile.brand_name,
      'BRAND_NAME' => @tenant_branding_profile.brand_name,
      'BRAND_TAGLINE' => @tenant_branding_profile.tagline,
      'LOGO' => attachment_path(@tenant_branding_profile.logo),
      'LOGO_DARK' => attachment_path(@tenant_branding_profile.logo_dark),
      'LOGO_THUMBNAIL' => attachment_path(@tenant_branding_profile.favicon),
      'PRIMARY_COLOR' => @tenant_branding_profile.primary_color,
      'PRIMARY_COLOR_RGB' => TenantBrandingProfile.hex_to_rgb(@tenant_branding_profile.primary_color),
      'SIDEBAR_COLOR_RGB' => TenantBrandingProfile.hex_to_rgb(@tenant_branding_profile.sidebar_color),
      'SIDEBAR_TEXT_COLOR_RGB' => TenantBrandingProfile.hex_to_rgb(@tenant_branding_profile.sidebar_text_color),
      'TENANT_BRANDING_ACCOUNT_ID' => @tenant_branding_profile.account_id
    }.compact
  end

  def attachment_path(attachment)
    return unless attachment.attached?

    Rails.application.routes.url_helpers.rails_blob_path(attachment, only_path: true)
  end

  def set_dashboard_scripts
    @dashboard_scripts = sensitive_path? ? nil : GlobalConfig.get_value('DASHBOARD_SCRIPTS')
  end

  def ensure_installation_onboarding
    redirect_to '/installation/onboarding' if ::Redis::Alfred.get(::Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING)
  end

  def render_hc_if_custom_domain
    domain = request.host
    return if domain == URI.parse(ENV.fetch('FRONTEND_URL', '')).host

    @portal = Portal.find_by(custom_domain: domain)
    return unless @portal

    @locale = @portal.default_locale
    request.variant = :documentation if @portal.layout == 'documentation'
    load_home_data
    render 'public/api/v1/portals/show', layout: 'portal', portal: @portal and return
  end

  def app_config
    {
      APP_VERSION: Chatwoot.config[:version],
      VAPID_PUBLIC_KEY: VapidService.public_key,
      ENABLE_ACCOUNT_SIGNUP: GlobalConfigService.load('ENABLE_ACCOUNT_SIGNUP', 'false'),
      FB_APP_ID: GlobalConfigService.load('FB_APP_ID', ''),
      INSTAGRAM_APP_ID: GlobalConfigService.load('INSTAGRAM_APP_ID', ''),
      TIKTOK_APP_ID: GlobalConfigService.load('TIKTOK_APP_ID', ''),
      FACEBOOK_API_VERSION: GlobalConfigService.load('FACEBOOK_API_VERSION', 'v18.0'),
      WHATSAPP_APP_ID: GlobalConfigService.load('WHATSAPP_APP_ID', ''),
      WHATSAPP_CONFIGURATION_ID: GlobalConfigService.load('WHATSAPP_CONFIGURATION_ID', ''),
      IS_ENTERPRISE: ChatwootApp.enterprise?,
      AZURE_APP_ID: GlobalConfigService.load('AZURE_APP_ID', ''),
      GIT_SHA: GIT_HASH,
      ALLOWED_LOGIN_METHODS: allowed_login_methods,
      ACTIVE_PLATFORM_BANNERS: active_platform_banners,
      INSTALLATION_LICENSE: Licensing::Installation.banner
    }
  end

  def active_platform_banners
    return [] unless ChatwootApp.chatwoot_cloud?

    PlatformBanner.active.order(created_at: :desc).as_json(only: %i[id banner_message banner_type updated_at])
  end

  def allowed_login_methods
    methods = ['email']
    methods << 'google_oauth' if GlobalConfigService.load('ENABLE_GOOGLE_OAUTH_LOGIN', 'true').to_s != 'false'
    methods << 'saml' if GlobalConfigService.load('ENABLE_SAML_SSO_LOGIN', 'true').to_s != 'false'
    methods
  end

  def set_application_pack
    @application_pack = if request.path.include?('/auth') || request.path.include?('/login')
                          'v3app'
                        else
                          'dashboard'
                        end
  end

  def sensitive_path?
    # dont load dashboard scripts on sensitive paths like password reset
    sensitive_paths = [edit_user_password_path].freeze

    # remove app prefix
    current_path = request.path.gsub(%r{^/app}, '')

    sensitive_paths.include?(current_path)
  end
end
