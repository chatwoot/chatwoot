# Records which of a contact's values came from a trusted source.
# Each mark holds a digest of the value the source vouched for, so the mark stops counting
# once the value changes, whichever write path changed it.
module VerifiableAttributes
  extend ActiveSupport::Concern

  # The identifier is marked too, so a visitor cannot move a verified session to another contact.
  VERIFIABLE_ATTRIBUTES = %w[identifier name email phone_number].freeze
  VERIFICATION_SOURCES = %w[jwt].freeze

  def attribute_verified?(attribute)
    mark = verified_attributes[attribute.to_s]
    return false if mark.blank?

    mark['digest'] == verified_value_digest(self[attribute])
  end

  # A mark stops counting once its value changes, so this checks every mark against the current value.
  def any_attribute_verified?
    VERIFIABLE_ATTRIBUTES.any? { |attribute| attribute_verified?(attribute) }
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
