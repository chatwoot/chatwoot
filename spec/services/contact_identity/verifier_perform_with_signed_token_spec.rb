require 'rails_helper'

# Checks a signed token from a business server to a verified proof, with stored signing keys.
# The tokens here are built by hand, as a business without ruby-jwt would build them.
RSpec.describe ContactIdentity::Verifier, '#perform' do
  let(:inbox) { create(:channel_widget).inbox }
  let!(:signing_key) { inbox.contact_identity_signing_keys.create! }
  let(:claims) { { identifier: 'user-123', name: 'Priya', email: 'priya@example.com' } }

  before { inbox.account.enable_features!(ContactIdentity::SigningKey::FEATURE) }

  def business_token(payload, secret, header: { alg: 'HS256', typ: 'JWT' })
    signing_input = [header, payload].map { |part| Base64.urlsafe_encode64(part.to_json, padding: false) }.join('.')
    signature = Base64.urlsafe_encode64(OpenSSL::HMAC.digest('SHA256', secret, signing_input), padding: false)
    "#{signing_input}.#{signature}"
  end

  # Each call loads the inbox again, as a new request would
  def verify(strategies: [ContactIdentity::Strategies::HmacStrategy, ContactIdentity::Strategies::JwtStrategy], **params)
    described_class.new(channel: Inbox.find(inbox.id).channel, identifier: params[:identifier], params: ActionController::Parameters.new(params),
                        strategies: strategies).perform
  end

  it 'verifies a token that a business signs with its own code' do
    proof = verify(identity_token: business_token(claims, signing_key.secret))

    expect(proof).to be_verified
    expect(proof.identifier).to eq 'user-123'
    expect(proof.attributes).to eq('name' => 'Priya', 'email' => 'priya@example.com')
  end

  it 'verifies a token whose header names a key, because the key name is not read' do
    token = business_token(claims, signing_key.secret, header: { alg: 'HS256', typ: 'JWT', kid: 'any-key-name' })

    expect(verify(identity_token: token)).to be_verified
  end

  it 'proves a whole-number identifier as a string' do
    proof = verify(identity_token: business_token({ identifier: 42 }, signing_key.secret))

    expect(proof.identifier).to eq '42'
  end

  it 'rejects a token whose claims were changed after signing' do
    header, _payload, signature = business_token(claims, signing_key.secret).split('.')
    forged_payload = Base64.urlsafe_encode64({ identifier: 'someone-else' }.to_json, padding: false)

    expect(verify(identity_token: [header, forged_payload, signature].join('.'))).not_to be_verified
  end

  it 'rejects a token signed with the key of another inbox' do
    other_key = create(:channel_widget).inbox.contact_identity_signing_keys.create!

    expect(verify(identity_token: business_token(claims, other_key.secret))).not_to be_verified
  end

  it 'rejects every token when the inbox has no signing key' do
    secret = signing_key.secret
    signing_key.destroy!

    expect(verify(identity_token: business_token(claims, secret))).not_to be_verified
  end

  describe 'key rotation' do
    it 'accepts the old and the new key during a rotation, and only the new key after it' do
      new_key = inbox.contact_identity_signing_keys.create!
      old_token = business_token(claims, signing_key.secret)
      new_token = business_token(claims, new_key.secret)

      expect([verify(identity_token: old_token), verify(identity_token: new_token)]).to all(be_verified)

      signing_key.destroy!

      expect(verify(identity_token: old_token)).not_to be_verified
      expect(verify(identity_token: new_token)).to be_verified
    end

    it 'does not let the inbox hold a third key' do
      inbox.contact_identity_signing_keys.create!

      expect { inbox.contact_identity_signing_keys.create! }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  describe 'token lifetime' do
    it 'accepts a token until its expiry and rejects it after' do
      token = business_token(claims.merge(exp: 1.minute.from_now.to_i), signing_key.secret)

      expect(verify(identity_token: token)).to be_verified

      travel 2.minutes do
        expect(verify(identity_token: token)).not_to be_verified
      end
    end

    it 'accepts a token without an expiry' do
      expect(verify(identity_token: business_token(claims, signing_key.secret))).to be_verified
    end

    it 'rejects a token that is not valid yet' do
      token = business_token(claims.merge(nbf: 1.hour.from_now.to_i), signing_key.secret)

      expect(verify(identity_token: token)).not_to be_verified
    end

    # A time claim must be a number of seconds. Other JSON types do not reach the time check.
    [
      { exp: [1] }, { exp: { at: 1 } }, { exp: true }, { exp: nil }, { exp: 'tomorrow' },
      { nbf: [1] }, { nbf: 'now' }
    ].each do |time_claim|
      it "gives an invalid proof when the token has #{time_claim.to_json}" do
        token = business_token(claims.merge(time_claim), signing_key.secret)

        expect(verify(identity_token: token)).to have_attributes(status: ContactIdentity::Proof::INVALID)
      end
    end
  end

  it 'gives an invalid proof when a request carries a token and an identifier hash' do
    identifier_hash = OpenSSL::HMAC.hexdigest('sha256', inbox.channel.hmac_token, 'user-123')

    proof = verify(identifier: 'user-123', identifier_hash: identifier_hash, identity_token: business_token(claims, signing_key.secret))

    expect(proof.status).to eq ContactIdentity::Proof::INVALID
  end

  it 'ignores the token when the verifier uses its default strategies' do
    proof = verify(identity_token: business_token(claims, signing_key.secret), strategies: described_class::DEFAULT_STRATEGIES)

    expect(proof).to be_none
  end
end
