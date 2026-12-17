# == Schema Information
#
# Table name: contact_inboxes
#
#  id                  :bigint           not null, primary key
#  hmac_verified       :boolean          default(FALSE)
#  pubsub_token        :string
#  verified_identifier :string
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  contact_id          :bigint
#  inbox_id            :bigint
#  source_id           :text             not null
#
# Indexes
#
#  index_contact_inboxes_on_contact_id              (contact_id)
#  index_contact_inboxes_on_inbox_id                (inbox_id)
#  index_contact_inboxes_on_inbox_id_and_source_id  (inbox_id,source_id) UNIQUE
#  index_contact_inboxes_on_pubsub_token            (pubsub_token) UNIQUE
#  index_contact_inboxes_on_source_id               (source_id)
#

class ContactInbox < ApplicationRecord
  include Pubsubable
  include RegexHelper
  validates :inbox_id, presence: true
  validates :contact_id, presence: true
  validates :source_id, presence: true
  validate :valid_source_id_format?

  belongs_to :contact
  belongs_to :inbox

  has_many :conversations, dependent: :destroy_async

  # contact_inboxes that are not associated with any conversation
  scope :stale_without_conversations, lambda { |time_period|
    left_joins(:conversations)
      .where('contact_inboxes.created_at < ?', time_period)
      .where(conversations: { contact_id: nil })
  }

  # The sessions that can read the contact's conversations. It applies the same rule as #verified?.
  def self.verified_for(contact)
    return where(contact: contact, verified_identifier: contact.identifier) if contact.identity_verified?

    where(contact: contact, hmac_verified: true)
  end

  # A session moves with its contact in a merge, so a flag alone cannot say whose identity it proved.
  # On a token identified contact, only a session that proved the current identifier counts.
  # Pass the contact when it is already loaded, so a list does not query it for each conversation.
  # The contact is gone for a short time before its sessions are deleted.
  def verified?(session_contact = nil)
    # Most sessions hold no proof, so this skips the contact query for them.
    return false if verified_identifier.blank? && !hmac_verified?

    session_contact ||= contact
    return verified_identifier == session_contact.identifier if session_contact&.identity_verified?

    hmac_verified?
  end

  # Conversation webhooks and dashboard events send the whole session. They keep the hmac_verified field,
  # which tells whether the session is verified, whatever proved it.
  def serializable_hash(options = nil)
    super.except('verified_identifier').merge('hmac_verified' => verified?)
  end

  def webhook_data
    {
      id: id,
      contact: contact.try(:webhook_data),
      inbox: inbox.webhook_data,
      account: inbox.account.webhook_data,
      current_conversation: current_conversation.try(:webhook_data),
      source_id: source_id
    }
  end

  def anonymous_caller?
    false
  end

  def current_conversation
    conversations.last
  end

  private

  def validate_twilio_source_id
    # https://www.twilio.com/docs/glossary/what-e164#regex-matching-for-e164
    if inbox.channel.medium == 'sms' && !TWILIO_CHANNEL_SMS_REGEX.match?(source_id)
      errors.add(:source_id, "invalid source id for twilio sms inbox. valid Regex #{TWILIO_CHANNEL_SMS_REGEX}")
    elsif inbox.channel.medium == 'whatsapp' && !TWILIO_CHANNEL_WHATSAPP_REGEX.match?(source_id)
      errors.add(:source_id, "invalid source id for twilio whatsapp inbox. valid Regex #{TWILIO_CHANNEL_WHATSAPP_REGEX}")
    end
  end

  def validate_whatsapp_source_id
    return if WHATSAPP_CHANNEL_REGEX.match?(source_id)

    errors.add(:source_id, "invalid source id for whatsapp inbox. valid Regex #{WHATSAPP_CHANNEL_REGEX}")
  end

  def valid_source_id_format?
    validate_twilio_source_id if inbox.channel_type == 'Channel::TwilioSms'
    validate_whatsapp_source_id if inbox.channel_type == 'Channel::Whatsapp'
  end
end

ContactInbox.prepend_mod_with('ContactInbox')
