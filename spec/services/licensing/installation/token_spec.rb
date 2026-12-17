require 'rails_helper'

RSpec.describe Licensing::Installation::Token, :installation_license do
  let(:pem) { license_key.public_to_pem }
  let(:payload) do
    { 'license_id' => 'l', 'customer' => 'c', 'installation_id' => 'i', 'plan' => 'p', 'features' => [], 'limits' => {},
      'not_before' => Time.current.iso8601, 'expires_at' => 1.month.from_now.iso8601, 'grace_days' => 3,
      'issued_at' => Time.current.iso8601 }
  end

  it 'verifies a token signed with the matching key' do
    token = described_class.sign(payload, license_key)
    expect(described_class.verify(token, pem)['license_id']).to eq('l')
  end

  it 'rejects a token signed by a different key' do
    token = described_class.sign(payload, OpenSSL::PKey.generate_key('ED25519'))
    expect { described_class.verify(token, pem) }.to raise_error(described_class::Invalid, /signature/)
  end

  it 'rejects a tampered payload' do
    prefix, _body, sig = described_class.sign(payload, license_key).split('.', 3)
    forged = described_class.b64(JSON.generate(payload.merge('limits' => { 'agents' => 9999 })))
    expect { described_class.verify([prefix, forged, sig].join('.'), pem) }.to raise_error(described_class::Invalid)
  end

  it 'rejects garbage and missing fields' do
    expect { described_class.verify('nonsense', pem) }.to raise_error(described_class::Invalid)
    token = described_class.sign(payload.except('customer'), license_key)
    expect { described_class.verify(token, pem) }.to raise_error(described_class::Invalid, /missing/)
  end

  it 'rejects unknown or negative limits' do
    expect { described_class.verify(described_class.sign(payload.merge('limits' => { 'foo' => 1 }), license_key), pem) }
      .to raise_error(described_class::Invalid, /unknown limit/)
    expect { described_class.verify(described_class.sign(payload.merge('limits' => { 'agents' => -1 }), license_key), pem) }
      .to raise_error(described_class::Invalid)
  end
end
