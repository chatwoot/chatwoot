require 'openssl'
require 'base64'

# Signed license file: "TKML1.<base64url(payload json)>.<base64url(ed25519 signature)>".
# The signature covers the literal "TKML1.<payload b64>" string, so no JSON canonicalisation is needed.
class Licensing::Installation::Token
  PREFIX = 'TKML1'.freeze
  REQUIRED = %w[license_id customer installation_id plan features limits not_before expires_at grace_days issued_at].freeze
  LIMIT_KEYS = %w[accounts agents inboxes messages].freeze

  class Invalid < StandardError; end

  def self.sign(payload, private_key)
    body = "#{PREFIX}.#{b64(JSON.generate(payload))}"
    "#{body}.#{b64(private_key.sign(nil, body))}"
  end

  # Returns the payload (string keys) when the signature verifies against ANY of the given public
  # keys (one or many, so the vendor key can be rotated) and the shape is valid, else raises Invalid.
  def self.verify(token, public_key_pems)
    prefix, payload_b64, sig_b64 = token.to_s.strip.split('.', 3)
    raise Invalid, 'malformed license' unless prefix == PREFIX && payload_b64.present? && sig_b64.present?

    signature = unb64(sig_b64)
    body = "#{prefix}.#{payload_b64}"
    raise Invalid, 'bad signature' unless Array(public_key_pems).any? { |pem| valid_signature?(pem, signature, body) }

    validate_shape!(JSON.parse(unb64(payload_b64)))
  rescue JSON::ParserError, ArgumentError
    raise Invalid, 'malformed or tampered license'
  end

  def self.valid_signature?(pem, signature, body)
    OpenSSL::PKey.read(pem).verify(nil, signature, body)
  rescue OpenSSL::PKey::PKeyError
    false
  end

  def self.validate_shape!(payload) # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
    raise Invalid, 'payload must be an object' unless payload.is_a?(Hash)

    missing = REQUIRED - payload.keys
    raise Invalid, "missing fields: #{missing.join(', ')}" if missing.any?
    raise Invalid, 'features must be an array' unless payload['features'].is_a?(Array)
    raise Invalid, 'limits must be an object' unless payload['limits'].is_a?(Hash)
    raise Invalid, 'bad grace_days' unless payload['grace_days'].is_a?(Integer) && payload['grace_days'] >= 0

    payload['limits'].each do |key, value|
      raise Invalid, "unknown limit #{key}" unless LIMIT_KEYS.include?(key)
      raise Invalid, "limit #{key} must be a non-negative integer or null" unless value.nil? || (value.is_a?(Integer) && value >= 0)
    end
    %w[not_before expires_at issued_at].each { |k| Time.iso8601(payload[k]) }
    payload
  end

  def self.b64(data)
    Base64.urlsafe_encode64(data, padding: false)
  end

  def self.unb64(data)
    Base64.urlsafe_decode64(data)
  end
end
