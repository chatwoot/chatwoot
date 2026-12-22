module InstallationLicenseHelper
  def license_key
    @license_key ||= OpenSSL::PKey.generate_key('ED25519')
  end

  def enable_installation_licensing!
    Licensing::Installation.public_key_pem = license_key.public_to_pem
    Licensing::Installation.reset_cache!
  end

  def disable_installation_licensing!
    Licensing::Installation.public_key_pem = nil
    Licensing::Installation.reset_cache!
  end

  def license_payload(overrides = {})
    now = Time.current
    {
      'license_id' => 'lic_test', 'customer' => 'ACME', 'installation_id' => InstallationState.instance.installation_id,
      'plan' => 'pro', 'features' => %w[channel_website channel_zalo_oa],
      'limits' => { 'accounts' => 2, 'agents' => 5, 'inboxes' => 3, 'messages' => 10 },
      'not_before' => (now - 1.day).iso8601, 'expires_at' => (now + 60.days).iso8601, 'grace_days' => 7,
      'issued_at' => now.iso8601
    }.merge(overrides)
  end

  def sign_license(overrides = {})
    Licensing::Installation::Token.sign(license_payload(overrides), license_key)
  end

  # A deterministically-corrupted token: flipping the LAST character of a base64 string is not
  # safe (its low bits are often unused padding, so the decoded bytes can be unchanged — about a
  # quarter of the time for a 64-byte Ed25519 signature). Flip a bit near the middle of the
  # signature instead, which is always significant.
  def forge_license(token = sign_license)
    prefix, payload_b64, sig_b64 = token.strip.split('.', 3)
    sig = Licensing::Installation::Token.unb64(sig_b64)
    sig[sig.bytesize / 2] = (sig.getbyte(sig.bytesize / 2) ^ 0xFF).chr
    [prefix, payload_b64, Licensing::Installation::Token.b64(sig)].join('.')
  end
end

RSpec.configure do |config|
  config.include InstallationLicenseHelper, :installation_license
  config.after(:each, :installation_license) { disable_installation_licensing! }
end
