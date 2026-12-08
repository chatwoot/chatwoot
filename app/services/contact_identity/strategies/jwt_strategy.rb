# Checks a token that the business signed with one of the inbox's signing keys.
# The token carries the contact's identifier and details as claims.
class ContactIdentity::Strategies::JwtStrategy < ContactIdentity::Strategies::BaseStrategy
  ALGORITHM = 'HS256'.freeze
  STRING_CLAIMS = %w[name email phone_number avatar_url].freeze
  HASH_CLAIMS = %w[custom_attributes].freeze

  def presented?
    params[:identity_token].present?
  end

  def verify
    claims = verified_claims
    return ContactIdentity::Proof.invalid unless claims.is_a?(Hash)

    token_identifier = identifier_in(claims)
    return ContactIdentity::Proof.invalid if token_identifier.blank?

    ContactIdentity::Proof.verified(identifier: token_identifier, attributes: attributes_in(claims))
  end

  private

  def verified_claims
    token = params[:identity_token]
    return unless token.is_a?(String)

    # The token does not name its key, so it is valid when any key of the inbox signed it.
    claims, _header = JWT.decode(token, signing_secrets, true, algorithm: ALGORITHM, verify_expiration: false, verify_not_before: false)
    # ruby-jwt raises NoMethodError when exp or nbf is not a number, so check the type before the time.
    JWT::Claims.verify_payload!(claims, :numeric, :exp, :nbf)
    claims
  rescue JWT::DecodeError
    nil
  end

  # Every caller of this strategy inherits the feature check. Without the feature no key can sign a valid token.
  def signing_secrets
    return [] unless channel.inbox.account.feature_enabled?(ContactIdentity::SigningKey::FEATURE)

    channel.inbox.contact_identity_signing_keys.map(&:secret)
  end

  # Claims can hold any JSON value, so a claim of the wrong type is dropped here.
  def attributes_in(claims)
    strings = claims.slice(*STRING_CLAIMS).select { |_claim, value| value.is_a?(String) }
    hashes = claims.slice(*HASH_CLAIMS).select { |_claim, value| value.is_a?(Hash) }
    strings.merge(hashes)
  end

  def identifier_in(claims)
    token_identifier = claims['identifier']
    return unless token_identifier.is_a?(String) || token_identifier.is_a?(Integer)

    token_identifier.to_s
  end
end
