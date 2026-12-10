# == Schema Information
#
# Table name: channel_whatsapp
#
#  id                             :bigint           not null, primary key
#  business_management_token      :text
#  message_templates              :jsonb
#  message_templates_last_updated :datetime
#  phone_number                   :string           not null
#  phone_number_health            :jsonb            not null
#  phone_number_health_checked_at :datetime
#  phone_number_health_error      :string
#  provider                       :string           default("default")
#  provider_config                :jsonb
#  created_at                     :datetime         not null
#  updated_at                     :datetime         not null
#  account_id                     :integer          not null
#
# Indexes
#
#  index_channel_whatsapp_on_phone_number                    (phone_number) UNIQUE
#  index_channel_whatsapp_on_phone_number_health_checked_at  (phone_number_health_checked_at)
#

class Channel::Whatsapp < ApplicationRecord
  include Channelable
  include Reauthorizable
  include OmittedBlobCalculable

  self.table_name = 'channel_whatsapp'

  default_scope do
    select(columns_without_message_templates)
  end

  def self.columns_without_message_templates
    @columns_without_message_templates ||= (column_names.map { |col| "#{table_name}.#{col}" } - ["#{table_name}.message_templates"]).freeze
  end

  def self.omitted_blob_columns
    columns_without_message_templates
  end

  EDITABLE_ATTRS = [:phone_number, :provider, { provider_config: {} }].freeze
  encrypts :business_management_token if Chatwoot.encryption_configured?

  # default at the moment is 360dialog lets change later.
  PROVIDERS = %w[default whatsapp_cloud].freeze
  before_validation :ensure_webhook_verify_token
  before_validation :ensure_webhook_token

  validates :provider, inclusion: { in: PROVIDERS }
  validates :phone_number, presence: true, uniqueness: true
  validate :validate_provider_config
  validate :validate_app_secret, if: :app_secret_required?

  after_create :sync_templates
  after_update_commit :log_credentials_transfer, if: :saved_change_to_provider_config?
  before_destroy :teardown_webhooks
  after_commit :setup_webhooks, on: :create, if: :should_auto_setup_webhooks?

  def name
    'Whatsapp'
  end

  def message_templates
    return super if new_record? || has_attribute?(:message_templates)

    self[:message_templates] = self.class.unscoped.where(id: id).pick(:message_templates)
    clear_attribute_changes([:message_templates])
    self[:message_templates]
  end

  def message_templates=(value)
    message_templates unless new_record? || has_attribute?(:message_templates)
    super
  end

  # Mirrors Channel::TwilioSms#voice_enabled? so the call subsystem can duck-type across providers.
  # Meta's Calling API is available to any whatsapp_cloud inbox (embedded-signup or manual keys);
  # only 360dialog (default provider) can't reach the call APIs.
  def voice_enabled?
    voice_calling_supported? &&
      provider_config['calling_enabled'].present? &&
      account.feature_enabled?('channel_voice')
  end

  # Mutes only the incoming side of calling; default on, so only an explicit false disables inbound.
  def inbound_calls_enabled?
    provider_config['inbound_calls_enabled'] != false
  end

  # Whether this inbox can do WhatsApp calling at all. Meta's Calling API is
  # reachable by any whatsapp_cloud inbox, so 360dialog inboxes can't be toggled
  # on even though calling_enabled would persist.
  def voice_calling_supported?
    provider == 'whatsapp_cloud'
  end

  def provider_service
    if provider == 'whatsapp_cloud'
      Whatsapp::Providers::WhatsappCloudService.new(whatsapp_channel: self)
    else
      Whatsapp::Providers::Whatsapp360DialogService.new(whatsapp_channel: self)
    end
  end

  def template_access_token
    return provider_config['api_key'] unless ChatwootApp.chatwoot_cloud? && provider_config['source'] == 'embedded_signup'

    business_management_token.presence || provider_config['api_key']
  end

  def serializable_hash(options = nil)
    super.except('business_management_token')
  end

  # Enables voice: turns calling on at Meta (idempotent), then re-registers webhooks
  # with the in-memory calling_enabled flag so the `calls` field is subscribed. The
  # flag is persisted only after registration succeeds, so a webhook failure can't
  # leave the inbox reporting voice_enabled? while the WABA isn't subscribed to calls.
  # Saved with validate: false to skip validate_provider_config's remote credential
  # re-check, which could spuriously fail and desync the flag from Meta.
  def enable_voice_calling!
    raise 'WhatsApp calling requires a whatsapp_cloud inbox' unless voice_calling_supported?
    raise 'WhatsApp calling requires the channel_voice feature' unless account.feature_enabled?('channel_voice')

    provider_service.update_calling_status('ENABLED')
    self.provider_config = provider_config.merge('calling_enabled' => true)
    webhook_setup_service.register_callback
    save!(validate: false)
  end

  # Disables voice: unsets calling_enabled (gates the call subsystem) and re-registers
  # webhooks, which drops `calls` from the subscription (best-effort, so a Meta outage
  # can't trap admins). Leaves Meta's WABA calling.status untouched.
  def disable_voice_calling!
    raise 'WhatsApp calling requires a whatsapp_cloud inbox' unless voice_calling_supported?

    self.provider_config = provider_config.merge('calling_enabled' => false)
    save!(validate: false)
    begin
      webhook_setup_service.register_callback
    rescue StandardError => e
      Rails.logger.warn "[WHATSAPP CALL] disable webhook re-subscribe failed: #{e.message}"
    end
  end

  # Whether the pending (unsaved) provider_config change drops the embedded_signup
  # source marker, i.e. this save is an embedded signup → manual setup transfer.
  def embedded_to_manual_transfer_pending?
    before, after = provider_config_change
    before&.dig('source') == 'embedded_signup' && after['source'] != 'embedded_signup'
  end

  def app_secret_pending?
    manual_cloud_setup? && provider_config['app_secret'].blank?
  end

  def mark_message_templates_updated
    # rubocop:disable Rails/SkipsModelValidations
    update_column(:message_templates_last_updated, Time.zone.now)
    # rubocop:enable Rails/SkipsModelValidations
  end

  delegate :send_message, to: :provider_service
  delegate :send_template, to: :provider_service
  delegate :sync_templates, to: :provider_service
  delegate :media_url, to: :provider_service
  delegate :api_headers, to: :provider_service

  # Meta can move a number to another Messaging account; its messages, calls and echo webhooks then name the new account in entry.id.
  def record_webhook_messaging_account(messaging_account_id)
    messaging_account_id = messaging_account_id.to_s
    return if messaging_account_id.blank? || messaging_account_id == provider_config['business_account_id'].to_s
    return if messaging_account_id == provider_config['webhook_messaging_account_id']

    with_lock do
      provider_config['webhook_messaging_account_id'] = messaging_account_id
      save!(validate: false)
    end
  end

  # Callers must first confirm the phone number is listed under messaging_account_id, and refresh the inbox cache after.
  # Reloads under the lock so config edits made during that check are kept, and skips the switch
  # if an admin changed the business account meanwhile.
  def adopt_webhook_messaging_account!(messaging_account_id, replacing:)
    with_lock do
      next false unless provider_config['webhook_messaging_account_id'] == messaging_account_id
      next false unless provider_config['business_account_id'] == replacing

      provider_config['business_account_id'] = provider_config.delete('webhook_messaging_account_id')
      # Templates belong to the Messaging account, so the old account's can no longer be sent.
      self.message_templates = {}
      # Skip the inbox touch: its cache refresh would share a second with the caller's and hide the new templates.
      Inbox.no_touching { save!(validate: false) }
      Rails.logger.info("[WHATSAPP] Business account switched for account #{account_id} inbox #{inbox&.id}: " \
                        "#{replacing} -> #{messaging_account_id}")
      true
    end
  end

  def send_contact_info_request(identifier, message)
    raise NotImplementedError, 'Contact information requests require a WhatsApp Cloud provider' unless provider == 'whatsapp_cloud'

    Whatsapp::Providers::WhatsappCloudContactInfoRequestService.perform(self, identifier, message)
  end

  def setup_webhooks(is_coexistence: nil)
    perform_webhook_setup(is_coexistence: is_coexistence)
  rescue StandardError => e
    Rails.logger.error "[WHATSAPP] Webhook setup failed: #{e.message}"
    prompt_reauthorization!
  end

  private

  def ensure_webhook_verify_token
    provider_config['webhook_verify_token'] ||= SecureRandom.hex(16) if provider == 'whatsapp_cloud'
  end

  def ensure_webhook_token
    return unless provider == 'default'

    # Derived for existing channels so concurrent saves register the same token with 360dialog.
    provider_config['webhook_token'] ||= if new_record?
                                           SecureRandom.hex(16)
                                         else
                                           OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, "whatsapp_webhook_token:#{id}")
                                         end
  end

  def validate_provider_config
    return if errors.any?

    errors.add(:provider_config, 'Invalid Credentials') unless provider_service.validate_provider_config?
  end

  def manual_cloud_setup?
    provider == 'whatsapp_cloud' && provider_config['source'] != 'embedded_signup'
  end

  def app_secret_required?
    return false unless manual_cloud_setup?

    previous_config = provider_config_in_database.to_h
    new_record? || provider_in_database != 'whatsapp_cloud' ||
      previous_config['app_secret'].present? || previous_config['source'] == 'embedded_signup'
  end

  def validate_app_secret
    errors.add(:provider_config, 'App secret is required') if provider_config['app_secret'].blank?
  end

  # Logs only the embedded signup → manual migration (the save drops the
  # embedded_signup source marker), so credential rotations on inboxes that are
  # already manual stay silent.
  def log_credentials_transfer
    before, after = saved_change_to_provider_config
    return unless before&.dig('source') == 'embedded_signup' && after['source'] != 'embedded_signup'

    Rails.logger.info("[WHATSAPP_EMBEDDED_TO_MANUAL] success account_id=#{account_id} channel_id=#{id}")
  end

  def perform_webhook_setup(is_coexistence: nil)
    webhook_setup_service(is_coexistence: is_coexistence).perform
  end

  def webhook_setup_service(is_coexistence: nil)
    Whatsapp::WebhookSetupService.new(self, provider_config['business_account_id'], provider_config['api_key'], is_coexistence: is_coexistence)
  end

  def teardown_webhooks
    Whatsapp::WebhookTeardownService.new(self).perform
  end

  def should_auto_setup_webhooks?
    # Embedded signup and Manual V2 run webhook setup explicitly so their API
    # responses can reflect the real result instead of swallowing callback errors.
    explicitly_configured_sources = %w[embedded_signup manual_setup_v2]
    provider == 'whatsapp_cloud' && explicitly_configured_sources.exclude?(provider_config['source'])
  end
end

Channel::Whatsapp.prepend_mod_with('Channel::Whatsapp')
