# == Schema Information
#
# Table name: integrations_hooks
#
#  id           :bigint           not null, primary key
#  access_token :string
#  hook_type    :integer          default("account")
#  settings     :jsonb
#  status       :integer          default("enabled")
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#  account_id   :integer
#  app_id       :string
#  inbox_id     :integer
#  reference_id :string
#
class Integrations::Hook < ApplicationRecord
  include Reauthorizable

  attr_readonly :app_id, :account_id, :inbox_id, :hook_type
  before_validation :ensure_hook_type, on: :create
  before_validation :normalize_shopify_reference_id, if: :shopify?
  after_create :trigger_setup_if_crm

  # TODO: Remove guard once encryption keys become mandatory (target 3-4 releases out).
  encrypts :access_token, deterministic: true if Chatwoot.encryption_configured?
  encrypts :shopify_refresh_token

  validates :account_id, presence: true
  validate :inbox_must_belong_to_account
  validates :app_id, presence: true
  validates :access_token, length: { maximum: ->(hook) { hook.app_id == 'stripe' ? MAX_TEXT_COLUMN_LENGTH : MAX_STRING_COLUMN_LENGTH } }
  validates :inbox_id, presence: true, if: -> { hook_type == 'inbox' }
  validates :reference_id, presence: true, format: { with: Shopify::ShopDomain::FORMAT }, if: :shopify?
  validates :reference_id,
            uniqueness: { case_sensitive: false, conditions: -> { where(app_id: 'shopify') } },
            if: :shopify?
  validate :validate_settings_json_schema
  validate :ensure_feature_enabled
  validate :ensure_exclusive_bot_provider, if: -> { dialogflow? && enabled? }
  validate :validate_openai_api_key, if: :validate_openai_api_key?
  validate :validate_cloudflare_realtimekit_credentials, if: :validate_cloudflare_realtimekit_credentials?
  validate :validate_google_translate_credentials, if: -> { google_translate? && settings_changed_or_enabling? }
  validate :validate_dialogflow_configuration, if: -> { dialogflow? && settings_changed_or_enabling? }
  validates_with LeadsquaredEndpointValidator, if: -> { app_id == 'leadsquared' }
  validates :app_id, uniqueness: { scope: [:account_id], unless: -> { app.present? && app.params[:allow_multiple_hooks].present? } }

  # TODO: This seems to be only used for slack at the moment
  # We can add a validator when storing the integration settings and toggle this in future
  enum :status, { disabled: 0, enabled: 1 }

  belongs_to :account
  belongs_to :inbox, optional: true
  has_secure_token :access_token

  enum :hook_type, { account: 0, inbox: 1 }

  def inbox_belongs_to_account?
    inbox.present? && inbox.account_id == account_id
  end

  def shopify_custom_app
    account.shopify_custom_app if app_id == 'shopify' && settings['custom_app_id'].present?
  end

  scope :with_shopify_custom_app_id, lambda { |custom_app_id|
    custom_app_id_field = Arel::Nodes::InfixOperation.new('->>', arel_table[:settings], Arel::Nodes.build_quoted('custom_app_id'))
    where(custom_app_id_field.eq(custom_app_id&.to_s))
  }

  scope :account_hooks, -> { where(hook_type: 'account') }
  scope :inbox_hooks, -> { where(hook_type: 'inbox') }

  def app
    @app ||= Integrations::App.find(id: app_id)
  end

  def slack?
    app_id == 'slack'
  end

  # Alert mode makes the Slack integration one way. Conversations are pushed to Slack,
  # but replies posted in the Slack thread are never synced back to the customer.
  def slack_alert_mode?
    slack? && settings['message_mode'] == 'alert'
  end

  def dialogflow?
    app_id == 'dialogflow'
  end

  def openai?
    app_id == 'openai'
  end

  def dyte?
    app_id == 'dyte'
  end

  def notion?
    app_id == 'notion'
  end

  def shopify?
    app_id == 'shopify'
  end

  def google_translate?
    app_id == 'google_translate'
  end

  def disable
    update(status: 'disabled')
  end

  def process_event(_event)
    # OpenAI integration migrated to Captain::EditorService
    # Other integrations (slack, dialogflow, etc.) handled via HookJob
    { error: 'No processor found' }
  end

  def feature_allowed?
    return true if app.blank?

    flag = app.params[:feature_flag]
    return true unless flag

    account.feature_enabled?(flag)
  end

  private

  def inbox_must_belong_to_account
    # Existing invalid links must remain disableable; their inbox and account are readonly.
    return if persisted? && disabled?
    return if inbox_id.blank? && inbox.blank?
    return if inbox_belongs_to_account?

    errors.add(:inbox_id, 'must belong to the same account as the hook')
  end

  def ensure_exclusive_bot_provider
    return unless inbox_belongs_to_account?

    provider = inbox.conflicting_bot_provider(:dialogflow)
    errors.add(:base, I18n.t('errors.inboxes.bot_provider_conflict', current_provider: provider, requested_provider: 'Dialogflow')) if provider
  end

  def ensure_feature_enabled
    return if shopify? && disabled?

    errors.add(:feature_flag, 'Feature not enabled') unless feature_allowed?
  end

  def ensure_hook_type
    return if app.blank?

    self.hook_type = app.params[:hook_type]
  end

  def normalize_shopify_reference_id
    self.reference_id = Shopify::ShopDomain.normalize(reference_id)
  end

  def validate_settings_json_schema
    return if app.blank? || app.params[:settings_json_schema].blank?
    return if legacy_dyte_settings_unchanged?

    errors.add(:settings, ': Invalid settings data') unless JSONSchemer.schema(app.params[:settings_json_schema]).valid?(settings)
  end

  def validate_openai_api_key?
    openai? && enabled? && (new_record? || openai_api_key_changed? || will_save_change_to_status?)
  end

  def validate_cloudflare_realtimekit_credentials?
    dyte? && enabled? && !legacy_dyte_settings_unchanged? &&
      (new_record? || cloudflare_realtimekit_credentials_changed? || will_save_change_to_status?)
  end

  def openai_api_key_changed?
    settings_api_key(settings) != settings_api_key(settings_in_database)
  end

  def cloudflare_realtimekit_credentials_changed?
    settings_cloudflare_realtimekit_credentials(settings) != settings_cloudflare_realtimekit_credentials(settings_in_database)
  end

  def legacy_dyte_settings_unchanged?
    dyte? && persisted? && !will_save_change_to_settings? && legacy_dyte_settings?(settings_in_database)
  end

  def legacy_dyte_settings?(value)
    return false if value.blank?

    %w[organization_id api_key].any? { |key| settings_value(value, key).present? } &&
      %w[account_id app_id api_token].none? { |key| settings_value(value, key).present? }
  end

  def validate_openai_api_key
    return if Integrations::Openai::KeyValidator.valid?(settings_api_key(settings))

    errors.add(:base, I18n.t('errors.openai.invalid_api_key'))
  end

  def validate_cloudflare_realtimekit_credentials
    result = Integrations::Cloudflare::RealtimeKitCredentialsValidator.validate(*settings_cloudflare_realtimekit_credentials(settings))
    return if result.success?

    errors.add(:base, I18n.t("errors.cloudflare.realtimekit.#{result.error}"))
  end

  def validate_google_translate_credentials
    return if Integrations::GoogleTranslate::CredentialsValidator.valid?(self)

    errors.add(:base, I18n.t('errors.google_translate.invalid_credentials'))
  end

  def settings_changed_or_enabling?
    new_record? || will_save_change_to_settings? || will_save_change_to_status?(to: 'enabled')
  end

  def validate_dialogflow_configuration
    configuration = Integrations::Dialogflow::Configuration.new(settings)
    errors.add(:base, I18n.t('errors.dialogflow.invalid_credentials')) unless configuration.valid_credentials?
    errors.add(:base, I18n.t('errors.dialogflow.invalid_region')) unless configuration.valid_region?
  end

  def settings_api_key(value)
    settings_value(value, 'api_key')
  end

  def settings_cloudflare_realtimekit_credentials(value)
    [
      settings_value(value, 'account_id'),
      settings_value(value, 'app_id'),
      settings_value(value, 'api_token')
    ]
  end

  def settings_value(value, key)
    value&.dig(key) || value&.dig(key.to_sym)
  end

  def trigger_setup_if_crm
    # we need setup services to create data prerequisite to functioning of the integration
    # in case of Leadsquared, we need to create a custom activity type for capturing conversations and transcripts
    # https://apidocs.leadsquared.com/create-new-activity-type-api/
    return unless crm_integration?

    ::Crm::SetupJob.perform_later(id)
  end

  def crm_integration?
    %w[leadsquared].include?(app_id)
  end
end

module Integrations::Hook::WooCommerceValidations
  extend ActiveSupport::Concern

  included do
    before_validation :normalize_woocommerce_store_url, if: :woocommerce?
    validates :reference_id, presence: true, uniqueness: { scope: :account_id, case_sensitive: false }, if: :woocommerce?
    validate :validate_woocommerce_store_url, if: :woocommerce?
  end

  def woocommerce?
    app_id == 'woocommerce'
  end

  private

  def normalize_woocommerce_store_url
    normalized = WooCommerce::StoreUrl.normalize(reference_id.presence || settings['store_url'])
    self.reference_id = normalized
    self.settings = settings.merge('store_url' => normalized)
  end

  def validate_woocommerce_store_url
    errors.add(:reference_id, 'is invalid') unless WooCommerce::StoreUrl.valid?(reference_id)
  end
end

Integrations::Hook.include Integrations::Hook::WooCommerceValidations
Integrations::Hook.include_mod_with('Concerns::IntegrationsHook')
