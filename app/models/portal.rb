# == Schema Information
#
# Table name: portals
#
#  id                    :bigint           not null, primary key
#  archived              :boolean          default(FALSE)
#  color                 :string
#  config                :jsonb
#  custom_domain         :string
#  header_text           :text
#  homepage_link         :string
#  name                  :string           not null
#  page_title            :string
#  password_digest       :string
#  slug                  :string           not null
#  ssl_settings          :jsonb            not null
#  created_at            :datetime         not null
#  updated_at            :datetime         not null
#  account_id            :integer          not null
#  channel_web_widget_id :bigint
#
# Indexes
#
#  index_portals_on_channel_web_widget_id  (channel_web_widget_id)
#  index_portals_on_custom_domain          (custom_domain) UNIQUE
#  index_portals_on_slug                   (slug) UNIQUE
#
class Portal < ApplicationRecord
  include Rails.application.routes.url_helpers
  include PortalConfigSchema

  DEFAULT_COLOR = '#1f93ff'.freeze

  ACCESS_DURATION = 7.days

  has_secure_password validations: false
  # Signs visitors in to a password protected portal; changing the password invalidates issued tokens.
  generates_token_for(:access, expires_in: ACCESS_DURATION) { password_salt }

  belongs_to :account
  has_many :categories, dependent: :destroy_async
  has_many :folders,  through: :categories
  has_many :articles, dependent: :destroy_async
  has_one_attached :logo
  has_one_attached :dark_logo
  has_many :inboxes, dependent: :nullify
  belongs_to :channel_web_widget, class_name: 'Channel::WebWidget', optional: true

  before_validation -> { normalize_empty_string_to_nil(%i[custom_domain homepage_link]) }
  validates :account_id, presence: true
  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true
  validates :custom_domain, uniqueness: true, allow_nil: true
  validates :color, format: { with: /\A#(?:\h{3}|\h{6})\z/ }, allow_blank: true
  before_validation :normalize_config
  validate :validate_config
  validate :validate_analytics
  validates :password, presence: true, if: -> { password_protected? && password_digest.blank? }
  validate :ensure_not_linked_to_inboxes, if: :password_protected?
  before_save -> { self.password_digest = nil }, unless: :password_protected?
  validates_with JsonSchemaValidator,
                 schema: PortalConfigSchema::CONFIG_PARAMS_SCHEMA,
                 attribute_resolver: ->(record) { record.config }

  scope :active, -> { where(archived: false) }

  # Analytics id fields and the format each must match. Formats keep values safe to
  # interpolate into markup. Add a provider here and its snippet in _portal_analytics.html.erb.
  ANALYTICS_CONFIG_FORMATS = {
    'gtm_container_id' => /\AGTM-[A-Z0-9]+\z/,
    'ga4_measurement_id' => /\AG-[A-Z0-9]+\z/,
    'hotjar_site_id' => /\A\d+\z/,
    'plausible_domain' => /\A[a-z0-9]([a-z0-9.-]*[a-z0-9])?\z/i,
    'amplitude_api_key' => /\A[a-z0-9]+\z/i,
    'clarity_project_id' => /\A[a-z0-9]+\z/i,
    'meta_pixel_id' => /\A\d+\z/
  }.freeze

  # TODO: 'website_token' is an unused reserved key; remove with a migration that scrubs it from existing portals' config
  CONFIG_JSON_KEYS = %w[allowed_locales default_locale draft_locales website_token social_profiles layout
                        locale_translations popular_content analytics visibility disable_search_indexing footer_text footer_columns].freeze

  def analytics
    value = config_value('analytics')
    value.is_a?(Hash) ? value : {}
  end

  # Reader per analytics id (e.g. portal.ga4_measurement_id) so the snippet partials stay simple.
  ANALYTICS_CONFIG_FORMATS.each_key do |key|
    define_method(key) { analytics[key].presence }
  end

  # Public Help Center origin: the portal's custom domain, else HELPCENTER_URL or FRONTEND_URL.
  def help_center_url
    root = (custom_domain || ChatwootApp.help_center_root).to_s
    root = "https://#{root}" if root.present? && root.exclude?('://')
    root.chomp('/')
  end

  def search_indexing_disabled?
    config_value('disable_search_indexing') == true
  end

  # Published articles whose public page carries a canonical link; an article's public locale is its category's locale.
  def search_indexable_articles
    return [] if search_indexing_disabled?

    published = articles.published.left_joins(:category)
    in_public_locale = published.where(categories: { locale: public_locale_codes })
                                .or(published.where(category_id: nil, locale: public_locale_codes))
    in_public_locale.reject(&:noindex?)
  end

  # Max number of recommended categories/articles shown per locale.
  POPULAR_CATEGORY_LIMIT = 3
  POPULAR_ARTICLE_LIMIT = 6

  def file_base_data(attachment = logo)
    {
      id: attachment.id,
      portal_id: id,
      file_type: attachment.content_type,
      account_id: account_id,
      file_url: url_for(attachment),
      blob_id: attachment.blob.signed_id,
      filename: attachment.filename.to_s
    }
  end

  def webhook_data
    {
      id: id,
      name: name,
      slug: slug
    }
  end

  def default_locale
    config_value('default_locale').presence || allowed_locale_codes.first || 'en'
  end

  def allowed_locale_codes
    allowed_locale_codes = normalize_locale_codes(config_value('allowed_locales'))
    return allowed_locale_codes if allowed_locale_codes.present?

    [config_value('default_locale').presence || 'en']
  end

  def draft_locale_codes
    allowed_locales = allowed_locale_codes
    drafted_locales = normalize_locale_codes(drafted_locale_values)

    allowed_locales.select { |locale| drafted_locales.include?(locale) }
  end

  def public_locale_codes
    allowed_locale_codes - draft_locale_codes
  end

  def draft_locale?(locale)
    draft_locale_codes.include?(locale)
  end

  def color
    self[:color].presence || DEFAULT_COLOR
  end

  def display_title(locale = default_locale)
    localized_value('page_title', locale).presence || localized_value('name', locale)
  end

  # Resolves a portal level field for a locale, falling back to the default
  # locale's value (its override or the base column) when the locale has no
  # override of its own.
  def localized_value(field, locale = default_locale)
    translations = config_value('locale_translations') || {}
    translations.dig(locale.to_s, field).presence ||
      translations.dig(default_locale, field).presence ||
      self[field]
  end

  def layout
    config_value('layout').presence || 'classic'
  end

  def popular_category_ids(locale = default_locale)
    Array(config.dig('popular_content', locale.to_s, 'category_ids')).first(POPULAR_CATEGORY_LIMIT)
  end

  def popular_article_ids(locale = default_locale)
    Array(config.dig('popular_content', locale.to_s, 'article_ids')).first(POPULAR_ARTICLE_LIMIT)
  end

  def social_profiles
    config_value('social_profiles') || {}
  end

  def widget_data
    { slug: slug, config: { allowed_locales: config&.dig('allowed_locales') } }
  end

  def remove_locale!(locale)
    transaction do
      update!(config: {
                allowed_locales: allowed_locale_codes - [locale],
                locale_translations: (config['locale_translations'] || {}).except(locale),
                popular_content: (config['popular_content'] || {}).except(locale)
              })
      articles.where(locale: locale).destroy_all
      categories.where(locale: locale).destroy_all
    end
  end

  def visibility
    config_value('visibility').presence || 'public'
  end

  def password_protected?
    visibility == 'private_with_password'
  end

  # The widget serializes the whole portal into a public page.
  def serializable_hash(options = nil)
    super.except('password_digest')
  end

  private

  # The widget cannot sign visitors in to a password protected help center.
  def ensure_not_linked_to_inboxes
    errors.add(:base, I18n.t('portals.password_protected.linked_to_inboxes')) if inboxes.exists?
  end

  def normalize_config
    self.config = persisted_config.merge((config || {}).deep_stringify_keys)
    config['allowed_locales'] = allowed_locale_codes
    config['default_locale'] = default_locale
    config['draft_locales'] = draft_locale_codes
    config['layout'] ||= 'documentation' if new_record?
  end

  def validate_config
    denied_keys = config.keys - CONFIG_JSON_KEYS
    errors.add(:config, "in portal on #{denied_keys.join(',')} is not supported.") if denied_keys.any?
    errors.add(:config, 'default locale cannot be drafted.') if draft_locale?(default_locale)
  end

  def validate_analytics
    ANALYTICS_CONFIG_FORMATS.each do |key, format|
      value = analytics[key]
      next if value.blank?

      errors.add(:config, "#{key.humanize} is invalid") unless value.to_s.match?(format)
    end
  end

  def normalize_locale_codes(locale_codes)
    Array(locale_codes).filter_map(&:presence).uniq
  end

  def persisted_config
    (attribute_in_database('config') || {}).deep_stringify_keys
  end

  def drafted_locale_values
    return config_value('draft_locales') if config_has_key?('draft_locales')

    persisted_config['draft_locales']
  end

  def config_has_key?(key)
    config.is_a?(Hash) && (config.key?(key) || config.key?(key.to_sym))
  end

  def config_value(key)
    return unless config.is_a?(Hash)

    config[key] || config[key.to_sym]
  end
end

Portal.include_mod_with('Concerns::Portal')
