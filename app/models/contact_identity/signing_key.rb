# == Schema Information
#
# Table name: contact_identity_signing_keys
#
#  id         :bigint           not null, primary key
#  secret     :string           not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  account_id :bigint           not null
#  inbox_id   :bigint           not null
#
# Indexes
#
#  index_contact_identity_signing_keys_on_account_id  (account_id)
#  index_contact_identity_signing_keys_on_inbox_id    (inbox_id)
#
class ContactIdentity::SigningKey < ApplicationRecord
  include PrefixedSecureToken

  # The account feature that turns on signed identity, for the key settings and for token checks.
  FEATURE = 'signed_identity'.freeze
  SECRET_PREFIX = 'cw_sk_'.freeze
  # HS256 needs a key of at least 32 bytes. This is the length of the random part after the prefix.
  SECRET_LENGTH = 64
  # Two keys let a business move to a new key before it removes the old one.
  MAX_KEYS_PER_INBOX = 2

  self.table_name = 'contact_identity_signing_keys'

  belongs_to :account
  belongs_to :inbox

  prefixed_secure_token :secret, prefix: SECRET_PREFIX, length: SECRET_LENGTH
  encrypts :secret if Chatwoot.encryption_configured?

  # The key belongs to the inbox's account, so it is never set from outside
  before_validation :set_account_from_inbox, on: :create
  validate :inbox_accepts_signed_tokens, on: :create
  validate :inbox_has_room_for_key, on: :create

  private

  def set_account_from_inbox
    self.account = inbox&.account
  end

  # Only website and API inboxes identify contacts, so a key on another inbox would never be read
  def inbox_accepts_signed_tokens
    return if inbox.blank? || inbox.web_widget? || inbox.api?

    errors.add(:inbox, I18n.t('errors.contact_identity.signing_key.inbox_not_supported'))
  end

  def inbox_has_room_for_key
    return if inbox.blank?

    # Two creates at the same time could both see room. Locking the inbox row makes the second one wait for the first.
    has_room = inbox.with_lock { inbox.contact_identity_signing_keys.count < MAX_KEYS_PER_INBOX }
    return if has_room

    errors.add(:base, I18n.t('errors.contact_identity.signing_key.limit_reached', limit: MAX_KEYS_PER_INBOX))
  end
end
