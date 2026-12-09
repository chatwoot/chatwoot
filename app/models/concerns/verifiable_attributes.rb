# Records which of a contact's values came from a trusted source.
# Each mark holds a digest of the value the source vouched for, so the mark stops counting
# once the value changes, whichever write path changed it.
module VerifiableAttributes
  extend ActiveSupport::Concern

  # The identifier is marked too, so a visitor cannot move a verified session to another contact.
  VERIFIABLE_ATTRIBUTES = %w[identifier name email phone_number].freeze
  SOURCE_JWT = 'jwt'.freeze
  VERIFICATION_SOURCES = [SOURCE_JWT].freeze

  class_methods do
    # Call it on the contacts of an account. The identifier is unique there, so one contact at most holds it.
    # A blank identifier names no contact, so it skips the lookup.
    def identifier_holder_has_verified_value?(identifier)
      return false if identifier.blank?

      find_by(identifier: identifier)&.any_attribute_verified? || false
    end
  end

  def attribute_verified?(attribute)
    mark = verified_attributes[attribute.to_s]
    return false if mark.blank?

    mark['digest'] == verified_value_digest(self[attribute])
  end

  # A trusted source vouched for the identifier, so the contact is token identified.
  def identity_verified?
    attribute_verified?(:identifier)
  end

  # A mark stops counting once its value changes, so this checks every mark against the current value.
  def any_attribute_verified?
    VERIFIABLE_ATTRIBUTES.any? { |attribute| attribute_verified?(attribute) }
  end

  # A verified session can read the contact's conversations. Callers use this to remove the flag
  # from sessions that did not prove the contact's identity. It clears every inbox except the kept session.
  def clear_verified_sessions(keep: nil)
    sessions = contact_inboxes.where(hmac_verified: true)
    sessions = sessions.where.not(id: keep.id) if keep
    # No callback, validation or event depends on this flag, so one query clears every session.
    sessions.update_all(hmac_verified: false) # rubocop:disable Rails/SkipsModelValidations
  end

  # Writes the values a trusted source vouches for and marks each one.
  def assign_verified_attributes(attributes, source:)
    raise ArgumentError, "Unknown verification source: #{source}" unless VERIFICATION_SOURCES.include?(source)

    trusted_values = attributes.to_h.stringify_keys.slice(*VERIFIABLE_ATTRIBUTES).compact_blank
    assign_attributes(trusted_values)
    # The digest must match the stored value, so the email takes its stored form now.
    prepare_email_attribute if trusted_values.key?('email')

    marks = trusted_values.keys.index_with do |attribute|
      { 'source' => source, 'digest' => verified_value_digest(self[attribute]) }
    end
    self.verified_attributes = verified_attributes.merge(marks)
  end

  private

  def verified_value_digest(value)
    Digest::SHA256.hexdigest(value.to_s)
  end
end
