# Writes the values a trusted source vouches for to the contact of the session that presented the proof,
# and marks that session as verified. Returns the contact that survives any merge.
#
# Provenance lives on each value. A contact counts as another token identity only while its identifier is verified.
# A contact that keeps a verified email or phone number without a verified identifier is joined by the next token
# that signs that value.
#
# ContactIdentifyAction handles visitor input, and it stays after HMAC is removed.
# This action keeps its own rules, so a change to one action does not touch the other.
class ContactIdentity::VerifiedIdentifyAction
  include UrlHelper

  # Email is resolved first, so a phone merge sees the contact that the email merge left.
  CLASHING_CLAIMS = %w[email phone_number].freeze
  LOG_PREFIX = '[VERIFIED_IDENTIFY]'.freeze
  # Inbox creation uses -1, and the IMAP mailbox uses positive inbox ids.
  IDENTITY_LOCK_NAMESPACE = -2

  # contact_inbox is the session that presented the proof. The contact is the one it belongs to.
  # source must be one of VerifiableAttributes::VERIFICATION_SOURCES.
  pattr_initialize [:contact_inbox!, :source!, :identifier!,
                    { name: nil, email: nil, phone_number: nil, custom_attributes: nil, avatar_url: nil }]

  def perform
    @contact = contact_inbox.contact
    @claims = validated_claims

    ActiveRecord::Base.transaction do
      lock_identity
      # Another proof may have changed or merged the contact while this one waited.
      @contact = contact_inbox.reload.contact
      raise ArgumentError, "Contact #{@contact.id} has another identifier" if identified_as_someone_else?

      join_identifier_holder
      resolve_clashes
      write_contact
      verify_session
    end
    enqueue_avatar_job
    @contact
  end

  private

  def account
    @account ||= @contact.account
  end

  # A bad identifier fails the request. A bad optional value is dropped, so the contact keeps its current value and mark.
  def validated_claims
    identifier_check = checked_value('identifier', identifier)
    identifier_check.errors.add(:identifier, :blank) if identifier.blank?
    raise ActiveRecord::RecordInvalid, identifier_check if identifier_check.errors.any?

    claims = { 'identifier' => identifier_check.identifier }
    optional_values.each do |attribute, value|
      check = checked_value(attribute, value)
      if check.errors.empty?
        claims[attribute] = check[attribute]
      else
        log("Dropped #{attribute} claim for contact #{@contact.id}: #{check.errors.full_messages_for(attribute).to_sentence}")
      end
    end
    claims
  end

  def optional_values
    { 'name' => name, 'email' => email, 'phone_number' => phone_number }.compact_blank
  end

  # Runs the contact's own validations on one value, and its normalisation, such as the lower case email.
  # Another contact holding the value is resolved later, so the uniqueness error is left out.
  def checked_value(attribute, value)
    check = Contact.new(account: account)
    check[attribute] = value
    check.valid?
    check.errors.delete(attribute.to_sym, :taken)
    check
  end

  # Proofs for one identity run one after the other, so the second sees what the first wrote.
  # Without this, two first proofs at once each clear the session that the other verified.
  # It locks the identity and not the contact row, so a slow merge does not block other writers of the contact.
  def lock_identity
    Contact.advisory_transaction_lock(IDENTITY_LOCK_NAMESPACE, [account.id, @claims['identifier']].to_json)
  end

  # A token never rewrites the identifier of the session's own contact. The caller moves the session to a new contact first.
  # A join through a verified email or phone number is another rule. See resolve_verified_clash.
  def identified_as_someone_else?
    @contact.identifier.present? && @contact.identifier != @claims['identifier']
  end

  def join_identifier_holder
    holder = account.contacts.find_by(identifier: @claims['identifier'])
    # Only the contact that holds the identifier can be token identified for it.
    @identity_was_verified = holder.present? && holder.identity_verified?
    return if holder.blank? || holder.id == @contact.id

    @contact = merge(base: holder, mergee: @contact)
  end

  def resolve_clashes
    # The phone rule compares the email the source vouched for, even when another contact keeps that email.
    @signed_email = @claims['email']
    CLASHING_CLAIMS.each do |attribute|
      next unless @claims.key?(attribute)

      other_contact = contact_holding(attribute)
      resolve_clash(attribute, other_contact) if other_contact.present? && other_contact.id != @contact.id
    end
  end

  # A signed value beats an unsigned one. The checks run in this order:
  # 1. The other contact holds the value as verified. See resolve_verified_clash.
  # 2. The other contact has an identifier. The value moves to this contact, and the two stay separate.
  # 3. The one exception: an unidentified contact with another email keeps an unsigned phone number. See holds_another_email?.
  # 4. Otherwise the two contacts merge.
  def resolve_clash(attribute, other_contact)
    if other_contact.attribute_verified?(attribute)
      resolve_verified_clash(attribute, other_contact)
    elsif other_contact.identifier.present?
      other_contact.update!(attribute => nil)
      log("Moved #{attribute} from contact #{other_contact.id} to contact #{@contact.id}")
    elsif attribute == 'phone_number' && holds_another_email?(other_contact)
      drop_claim(attribute, "contact #{other_contact.id} holds it with another email")
    else
      merge_with(other_contact)
    end
  end

  # A contact with a verified identifier is another token identity, so it keeps the value.
  # Without a verified identifier, the verified value is what ties the contact to a token, so this token joins it.
  # A verified phone number came from a token, so the exception for channel phone numbers does not apply.
  # Every mark comes from a token today. When a channel starts to mark its numbers, this join must apply
  # only to marks that a token wrote. Otherwise a token would merge into a channel contact.
  def resolve_verified_clash(attribute, other_contact)
    if other_contact.identity_verified?
      drop_claim(attribute, "contact #{other_contact.id} holds it as verified with a verified identifier")
    else
      merge_with(other_contact)
    end
  end

  def contact_holding(attribute)
    return account.contacts.from_email(@claims['email']) if attribute == 'email'

    account.contacts.find_by(phone_number: @claims['phone_number'])
  end

  # This is the one case where a signed value does not win.
  # A contact with a phone number and no identifier is what a WhatsApp or SMS contact looks like.
  # The person wrote from that number, so it is real, but channels do not mark their numbers as verified yet.
  # Another email is a sign that it is another person. So that contact keeps the number, and the two do not merge.
  # If the number moved, that person's first message in a new inbox would land on this contact.
  # A contact with an identifier does not get this exception. Few channel contacts have one, and the business signed the number.
  # Remove this exception when channels mark the phone numbers they supply.
  def holds_another_email?(other_contact)
    own_email = @signed_email || @contact.email
    return false if other_contact.email.blank? || own_email.blank?

    other_contact.email != own_email
  end

  # The contact that holds the identifier survives, and the other contact's identifier is dropped.
  # Without one, the contact that holds the clashing value survives and takes the identifier when the claims are written.
  # Either way the other contact's identifier is blank or not verified, so the token's identifier replaces it.
  def merge_with(other_contact)
    if @contact.identifier == @claims['identifier']
      merge(base: @contact, mergee: other_contact)
    else
      @contact = merge(base: other_contact, mergee: @contact)
    end
  end

  def merge(base:, mergee:)
    log("Merging contact #{mergee.id} into contact #{base.id}")
    ContactMergeAction.new(account: account, base_contact: base, mergee_contact: mergee).perform
  end

  def drop_claim(attribute, reason)
    @claims.delete(attribute)
    log("Skipped #{attribute} claim for contact #{@contact.id}: #{reason}")
  end

  def write_contact
    @contact.assign_verified_attributes(@claims, source: source)
    @contact.custom_attributes = (@contact.custom_attributes || {}).deep_merge(custom_attributes.deep_stringify_keys) if custom_attributes.present?
    @contact.save! if @contact.changed?
  end

  def verify_session
    # The first token for the identity removes the verified flag from sessions that did not present it.
    # A later token keeps the sessions that earlier tokens verified.
    @contact.clear_verified_sessions(keep: contact_inbox) unless @identity_was_verified
    # A merge moves the session in the database and can clear its flag, so it is read again first.
    contact_inbox.reload.update!(hmac_verified: true)
  end

  def enqueue_avatar_job
    return if avatar_url.blank? || @contact.avatar.attached?
    return unless url_valid?(avatar_url)

    Avatar::AvatarFromUrlJob.perform_later(@contact, avatar_url)
  end

  def log(message)
    Rails.logger.info("#{LOG_PREFIX} #{message} in account #{account.id}")
  end
end
