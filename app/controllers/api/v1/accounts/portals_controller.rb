class Api::V1::Accounts::PortalsController < Api::V1::Accounts::BaseController
  include ::FileTypeHelper

  before_action :fetch_portal, except: [:index, :create]
  before_action :check_authorization
  before_action :validate_analytics_params, only: [:create, :update]
  before_action :set_current_page, only: [:index]

  def index
    @portals = Current.account.portals
  end

  def show
    @all_articles = @portal.articles
    @articles = @all_articles.search(locale: params[:locale])
  end

  def create
    @portal = Current.account.portals.build(portal_params.merge(live_chat_widget_params))
    @portal.custom_domain = parsed_custom_domain
    @portal.save!
    process_attached_logos
  end

  def update
    ActiveRecord::Base.transaction do
      # Lock the row so concurrent saves merge onto the latest committed config
      # instead of a stale snapshot, which would drop the other save's keys.
      @portal.lock!
      @portal.update!(portal_params.merge(live_chat_widget_params)) if params[:portal].present?
      # @portal.custom_domain = parsed_custom_domain
      process_attached_logos
    rescue ActiveRecord::RecordInvalid => e
      render_record_invalid(e)
    end
  end

  def destroy
    @portal.destroy!
    head :ok
  end

  def archive
    @portal.update(archive: true)
    head :ok
  end

  def logo
    logo = ActiveModel::Type::Boolean.new.cast(params[:dark]) ? @portal.dark_logo : @portal.logo
    logo.purge if logo.attached?
    head :ok
  end

  def remove_locale
    locale = params.permit(:locale).require(:locale)
    return render_could_not_create_error(I18n.t('portals.remove_locale.default_locale')) if locale == @portal.default_locale

    @portal.remove_locale!(locale)
    render :update
  end

  def send_instructions
    email = permitted_params[:email]
    return render_could_not_create_error(I18n.t('portals.send_instructions.email_required')) if email.blank?
    return render_could_not_create_error(I18n.t('portals.send_instructions.invalid_email_format')) unless valid_email?(email)
    return render_could_not_create_error(I18n.t('portals.send_instructions.custom_domain_not_configured')) if @portal.custom_domain.blank?

    PortalInstructionsMailer.send_cname_instructions(
      portal: @portal,
      recipient_email: email
    ).deliver_later

    render json: { message: I18n.t('portals.send_instructions.instructions_sent_successfully') }, status: :ok
  end

  def process_attached_logos
    attach_blob(@portal.logo, params[:blob_id]) if params[:blob_id].present?
    attach_blob(@portal.dark_logo, params[:dark_logo_blob_id]) if params[:dark_logo_blob_id].present?
  end

  private

  def attach_blob(attachment, blob_id)
    blob = AccountBlobFinder.new(Current.account).find_signed(blob_id)
    attachment.attach(blob) if blob
  end

  def fetch_portal
    @portal = Current.account.portals.find_by!(slug: permitted_params[:id])
  end

  def permitted_params
    params.permit(:id, :email)
  end

  def validate_analytics_params
    analytics = params.dig(:portal, :config, :analytics)
    return if analytics.blank?

    valid = analytics.respond_to?(:each_pair) &&
            analytics.keys.all? { |key| Portal::ANALYTICS_CONFIG_FORMATS.key?(key.to_s) } &&
            analytics.values.all?(String)
    return if valid

    render json: { error: I18n.t('portals.analytics.invalid_configuration') }, status: :unprocessable_entity
  end

  def portal_params
    keys = [:id, :color, :custom_domain, :header_text, :homepage_link, :name, :page_title, :slug, :archived]
    keys << :password if Current.account_user&.administrator?
    params.require(:portal).permit(*keys, { config: config_param_keys })
  end

  def config_param_keys
    keys = [:default_locale, :layout, :disable_search_indexing, :footer_text, { allowed_locales: [] }, { draft_locales: [] },
            { social_profiles: %i[facebook x instagram linkedin youtube tiktok github whatsapp] },
            { footer_columns: [:name, { links: %i[label url] }] },
            { locale_translations: locale_translation_keys.index_with { %i[name page_title header_text] } },
            { popular_content: popular_content_keys.index_with { { category_ids: [], article_ids: [] } } }]
    # Analytics injects tracking scripts into every public page and visibility decides who can read the
    # portal, so keep both admin-only even though Enterprise lets knowledge_base_manage roles edit other settings.
    keys.push(:visibility, { analytics: Portal::ANALYTICS_CONFIG_FORMATS.keys.map(&:to_sym) }) if Current.account_user&.administrator?
    keys
  end

  def locale_translation_keys
    params.dig(:portal, :config, :locale_translations)&.keys || []
  end

  def popular_content_keys
    params.dig(:portal, :config, :popular_content)&.keys || []
  end

  def live_chat_widget_params
    permitted_params = params.permit(:inbox_id)
    return {} unless permitted_params.key?(:inbox_id)
    return { channel_web_widget_id: nil } if permitted_params[:inbox_id].blank?

    inbox = Current.account.inboxes.find(permitted_params[:inbox_id])
    return {} unless inbox.web_widget?

    { channel_web_widget_id: inbox.channel.id }
  end

  def set_current_page
    @current_page = params[:page] || 1
  end

  def parsed_custom_domain
    return @portal.custom_domain if @portal.custom_domain.blank?

    domain = URI.parse(@portal.custom_domain)
    domain.is_a?(URI::HTTP) ? domain.host : @portal.custom_domain
  end

  def valid_email?(email)
    ValidEmail2::Address.new(email).valid?
  end
end

Api::V1::Accounts::PortalsController.prepend_mod_with('Api::V1::Accounts::PortalsController')
