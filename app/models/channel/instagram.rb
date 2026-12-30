# == Schema Information
#
# Table name: channel_instagram
#
#  id               :bigint           not null, primary key
#  access_token     :string           not null
#  auth_type        :string           default("instagram_login"), not null
#  expires_at       :datetime
#  provider_name    :string
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  account_id       :integer          not null
#  configuration_id :string
#  instagram_id     :string           not null
#
# Indexes
#
#  index_channel_instagram_on_instagram_id  (instagram_id) UNIQUE
#
class Channel::Instagram < ApplicationRecord
  include Channelable
  include Reauthorizable
  self.table_name = 'channel_instagram'

  # TODO: Remove guard once encryption keys become mandatory (target 3-4 releases out).
  encrypts :access_token if Chatwoot.encryption_configured?

  AUTHORIZATION_ERROR_THRESHOLD = 1
  MESSAGING_WEBHOOK_FIELDS = %w[messages message_reactions messaging_seen].freeze
  COMMENT_WEBHOOK_FIELDS = %w[comments].freeze

  enum :auth_type, { instagram_login: 'instagram_login', unified_login: 'unified_login' }

  validates :access_token, presence: true
  validates :access_token, length: { maximum: ->(channel) { channel.unified_login? ? MAX_TEXT_COLUMN_LENGTH : MAX_STRING_COLUMN_LENGTH } }
  validates :instagram_id, uniqueness: true, presence: true

  after_create_commit :subscribe, unless: :unified_login?
  before_destroy :unsubscribe

  def name
    'Instagram'
  end

  def create_contact_inbox(instagram_id, name)
    @contact_inbox = ::ContactInboxWithContactBuilder.new({
                                                            source_id: instagram_id,
                                                            inbox: inbox,
                                                            contact_attributes: { name: name }
                                                          }).perform
  end

  def subscribe
    subscribe!
  rescue StandardError => e
    raise if unified_login?

    Rails.logger.debug { "Rescued: #{e.inspect}" }
    true
  end

  def self.comments_enabled?
    ActiveModel::Type::Boolean.new.cast(GlobalConfigService.load('ENABLE_INSTAGRAM_CHANNEL_COMMENTS', false)) == true
  end

  # Opt-in for bots (agent bots, Captain) to handle comment threads and reply publicly
  def self.comment_bot_replies_enabled?
    ActiveModel::Type::Boolean.new.cast(GlobalConfigService.load('ENABLE_INSTAGRAM_COMMENT_BOT_REPLIES', false)) == true
  end

  # Tokens granted before comment management was requested cannot subscribe to `comments`.
  # Fall back to the messaging fields so direct messages keep working; reauthorizing the
  # inbox grants the new permission and resubscribes with comments.
  def subscribe!
    return subscribe_webhook_fields!(MESSAGING_WEBHOOK_FIELDS) unless self.class.comments_enabled?

    subscribe_comments!
  rescue Instagram::ConnectionError, Instagram::UnifiedLoginService::Error => e
    raise unless self.class.comments_enabled?

    Rails.logger.warn("Instagram comments subscription unavailable for channel #{id}: #{e.message}")
    subscribe_webhook_fields!(MESSAGING_WEBHOOK_FIELDS)
  end

  # Strict variant: raises when the `comments` field cannot be subscribed.
  def subscribe_comments!
    subscribe_webhook_fields!(MESSAGING_WEBHOOK_FIELDS + COMMENT_WEBHOOK_FIELDS)
  end

  def unsubscribe
    token = unified_login? ? self[:access_token] : access_token
    HTTParty.delete(
      "#{base_uri}/#{instagram_id}/subscribed_apps",
      query: {
        access_token: token
      }
    )
    true
  rescue StandardError => e
    Rails.logger.debug { "Rescued: #{e.inspect}" }
    true
  end

  def access_token
    return Instagram::RefreshOauthTokenService.new(channel: self).access_token unless unified_login?

    prompt_reauthorization! if persisted? && expires_at.present? && expires_at <= Time.current && !reauthorization_required?
    self[:access_token]
  end

  def authorization_error!
    return if unified_login? && reauthorization_required?

    super
  end

  def find_message_by_source_id(source_id)
    return if source_id.blank?

    source_ids = unified_login? ? Instagram::MessageId.aliases(source_id) : [source_id]
    inbox.messages.find_by(source_id: source_ids)
  end

  def base_uri
    host = unified_login? ? 'graph.facebook.com' : 'graph.instagram.com'
    "https://#{host}/#{GlobalConfigService.load('INSTAGRAM_API_VERSION', 'v22.0')}"
  end

  private

  # ref https://developers.facebook.com/docs/instagram-platform/webhooks#enable-subscriptions
  def subscribe_webhook_fields!(fields)
    return Instagram::UnifiedLoginService.new(access_token: access_token).subscribe(instagram_id, fields: fields) if unified_login?

    response = HTTParty.post(
      "#{base_uri}/#{instagram_id}/subscribed_apps",
      query: {
        subscribed_fields: fields,
        access_token: access_token
      }
    )
    raise Instagram::ConnectionError, I18n.t('instagram.subscription_failed') unless response.success? && response.parsed_response['success'] == true

    response
  end
end
