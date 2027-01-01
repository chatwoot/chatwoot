require 'rails_helper'

# rubocop:disable RSpec/DescribeClass
RSpec.describe 'SAML OmniAuth setup' do
  let(:strategy) { OmniAuth::Strategies::SAML.new(->(_env) { [404, {}, []] }, setup: SAML_SETUP_PROC) }
  let(:rotating_certificates) { Array.new(2) { build(:account_saml_settings).certificate } }
  let(:rotating_settings) { create(:account_saml_settings, certificate: rotating_certificates.join) }
  let(:single_certificate_settings) { create(:account_saml_settings) }

  def run_callback(account)
    env = Rack::MockRequest.env_for("/omniauth/saml/callback?account_id=#{account.id}", method: 'POST')
    env['rack.session'] = {}
    strategy.call(env)
    env['omniauth.strategy']
  end

  def ruby_saml_settings_for(account)
    OneLogin::RubySaml::Settings.new(run_callback(account).options)
  end

  before do
    allow(OmniAuth.config).to receive_messages(test_mode: false, on_failure: ->(_env) { [401, {}, []] })
  end

  it 'runs each request on its own copy of the strategy options' do
    request_strategy = run_callback(rotating_settings.account)

    expect(request_strategy).not_to equal(strategy)
    expect(request_strategy.options).not_to equal(strategy.options)
    expect(strategy.options[:idp_cert_multi]).to be_nil
  end

  it 'uses both signing certificates during rotation without carrying them into the next request' do
    rotating = ruby_saml_settings_for(rotating_settings.account)
    single = ruby_saml_settings_for(single_certificate_settings.account)

    expect(rotating.get_idp_cert_multi[:signing].map(&:to_pem)).to eq(rotating_certificates)
    expect(single.get_idp_cert_multi).to be_nil
    expect(single.get_idp_cert.to_pem).to eq(single_certificate_settings.certificate)
  end

  it 'uses only the certificate recognized by the cross-account trust check' do
    trusted_certificate = single_certificate_settings.certificate
    ignored_certificate = build(:account_saml_settings).certificate
    # OpenSSL ignores a PEM block whose header doesn't start on its own line.
    settings = create(:account_saml_settings, certificate: "prefix#{ignored_certificate}#{trusted_certificate}")

    expect(single_certificate_settings.trusts_identity_provider_of?(settings)).to be(true)

    saml = ruby_saml_settings_for(settings.account)

    expect(saml.get_idp_cert_multi).to be_nil
    expect(saml.get_idp_cert.to_pem).to eq(trusted_certificate)
  end
end
# rubocop:enable RSpec/DescribeClass
