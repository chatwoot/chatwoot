require 'rails_helper'

describe BaseTokenService do
  let(:payload) { { user_id: 1, exp: 5.minutes.from_now.to_i } }
  let(:token_service) { described_class.new(payload: payload) }

  describe '#generate_token' do
    it 'generates a JWT token with the provided payload' do
      token = token_service.generate_token
      expect(token).to be_present
      expect(token).to be_a(String)
    end

    it 'encodes the payload correctly' do
      token = token_service.generate_token
      decoded = JWT.decode(token, Rails.application.secret_key_base, true, algorithm: 'HS256').first
      expect(decoded['user_id']).to eq(1)
    end
  end

  describe '#decode_token' do
    let(:token) { token_service.generate_token }
    let(:decoder_service) { described_class.new(token: token) }

    it 'decodes a valid JWT token' do
      decoded = decoder_service.decode_token
      expect(decoded[:user_id]).to eq(1)
    end

    it 'returns empty hash for invalid token' do
      invalid_service = described_class.new(token: 'invalid_token')
      expect(invalid_service.decode_token).to eq({})
    end

    it 'rejects a signed token with a non-numeric not-before claim' do
      signed_token = JWT::Token.new(payload: payload.merge(nbf: 'tomorrow'))
      signed_token.sign!(algorithm: 'HS256', key: Rails.application.secret_key_base)

      expect(described_class.new(token: signed_token.jwt).decode_token).to eq({})
    end

    it 'returns empty hash for expired token' do
      expired_payload = { user_id: 1, exp: 1.minute.ago.to_i }
      expired_token = JWT.encode(expired_payload, Rails.application.secret_key_base, 'HS256')
      expired_service = described_class.new(token: expired_token)
      expect(expired_service.decode_token).to eq({})
    end

    it 'refuses to decode a forged token when the secret is a known placeholder' do
      placeholder = 'replace_with_lengthy_secure_hex'
      forged = JWT.encode(payload, placeholder, 'HS256')
      allow(Rails.application).to receive(:secret_key_base).and_return(placeholder)

      expect { described_class.new(token: forged).decode_token }
        .to raise_error(RuntimeError, /SECRET_KEY_BASE is set to a placeholder/)
    end
  end

  describe 'placeholder secret key base' do
    before do
      allow(Rails.application).to receive(:secret_key_base)
        .and_return('__SECRET_KEY_BASE_PLACEHOLDER__')
    end

    it 'refuses to sign tokens' do
      expect { token_service.generate_token }
        .to raise_error(RuntimeError, /SECRET_KEY_BASE is set to a placeholder/)
    end
  end
end
