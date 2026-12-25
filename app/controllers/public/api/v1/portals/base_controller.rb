class Public::Api::V1::Portals::BaseController < PublicController
  include SwitchLocale
  include PortalAccess

  before_action :show_plain_layout
  before_action :set_color_scheme
  before_action :set_global_config
  before_action :ensure_active_account
  before_action :ensure_portal_access
  around_action :set_locale
  after_action :allow_iframe_requests
  after_action :disallow_search_indexing
  after_action :allow_shared_caching

  PORTAL_LAYOUTS = %w[classic documentation].freeze
  # Lets a CDN in front of the help center serve public pages from cache; browsers still revalidate on every visit.
  SHARED_CACHE_CONTROL = 'public, s-maxage=300, stale-while-revalidate=86400'.freeze

  private

  def canonical_url_for(path)
    return unless canonical_page?

    "#{@portal.help_center_url}#{path}"
  end

  def canonical_page?
    return false if @is_plain_layout_enabled || @is_internal_preview
    return false if @portal.search_indexing_disabled? || @article&.noindex?

    locale = @article ? @article.public_locale : @locale
    @portal.public_locale_codes.include?(locale)
  end

  def show_plain_layout
    @is_plain_layout_enabled = params[:show_plain_layout] == 'true'
  end

  def set_color_scheme
    @theme_from_params = params[:theme] if %w[dark light].include?(params[:theme])
  end

  def set_portal_layout
    @portal_layout = PORTAL_LAYOUTS.include?(@portal&.layout) ? @portal.layout : 'classic'
  end

  def set_view_variant
    request.variant = if @is_plain_layout_enabled
                        :plain
                      elsif @portal_layout == 'documentation'
                        :documentation
                      end
  end

  def portal
    @portal ||= Portal.find_by!(slug: params[:slug], archived: false)
  end

  def set_locale(&)
    switch_locale_with_portal(&) if params[:locale].present?
    switch_locale_with_article(&) if params[:article_slug].present?

    yield
  end

  def switch_locale_with_portal(&)
    # Keep @locale as the portal's own locale code (e.g. th_TH) for content queries,
    # while UI translations fall back to an available I18n locale (e.g. th).
    @locale = params[:locale]

    I18n.with_locale(validate_and_get_locale(@locale), &)
  end

  def switch_locale_with_article(&)
    article = Article.find_by(slug: params[:article_slug])
    Rails.logger.info "Article: not found for slug: #{params[:article_slug]}"
    render_404 && return if article.blank?

    @locale = if article.category.present?
                article.category.locale
              else
                article.locale
              end
    I18n.with_locale(validate_and_get_locale(@locale), &)
  end

  def allow_iframe_requests
    response.headers.delete('X-Frame-Options') if @is_plain_layout_enabled
  end

  def disallow_search_indexing
    response.headers['X-Robots-Tag'] = 'noindex' if @portal&.search_indexing_disabled? || @article&.noindex? || @is_internal_preview
  end

  def allow_shared_caching
    return unless response.ok? && response.media_type == 'text/html'
    return if request.query_string.present? || @is_internal_preview

    response.headers['CDN-Cache-Control'] = SHARED_CACHE_CONTROL
  end

  def render_404
    portal
    # set_locale can render_404 before the child's set_view_variant runs; set it here so plain 404s stay chrome-less
    set_view_variant
    render 'public/api/v1/portals/error/404', status: :not_found
  end

  # On a custom domain the host decides which portal is served, whatever the slug says,
  # so check access again once that portal is selected.
  def ensure_custom_domain_request
    super
    ensure_active_account unless performed?
    ensure_portal_access unless performed?
  end

  def ensure_active_account
    return if portal.account.active?

    no_store
    head :not_found
  end

  def ensure_portal_access
    return unless portal.password_protected?

    response.headers['X-Robots-Tag'] = 'noindex, nofollow'
    no_store
    render_portal_password(status: :unauthorized) unless portal_access_granted?(portal)
  end

  def render_portal_password(status:)
    return head status unless request.format.html?

    @locale = params[:locale] || portal.default_locale
    @return_to = request.get? ? request.fullpath : params[:return_to]
    I18n.with_locale(validate_and_get_locale(@locale)) do
      render 'public/api/v1/portals/password', layout: false, status: status
    end
  end

  def set_global_config
    @global_config = GlobalConfig.get('LOGO_THUMBNAIL', 'BRAND_NAME', 'BRAND_URL', 'INSTALLATION_NAME')
  end
end
