require 'rails_helper'

RSpec.describe Integrations::Stripe::Connection do
  let(:credentials) { { access_token: 'existing-access', refresh_token: 'existing-refresh', expires_at: 30.minutes.from_now.to_i } }
  let(:hook) { create(:integrations_hook, app_id: 'stripe', access_token: credentials.to_json) }
  let(:connection) { described_class.new(hook) }

  before do
    allow(GlobalConfig).to receive(:get_value).and_call_original
    allow(GlobalConfig).to receive(:get_value).with('STRIPE_APP_SECRET_KEY').and_return('sk_test_app')
  end

  it 'reuses a valid token without calling Stripe' do
    expect(connection.api_token).to eq('existing-access')
    expect(WebMock).not_to have_requested(:post, 'https://api.stripe.com/v1/oauth/token')
  end

  it 'refreshes an expiring token and persists the rotated refresh token' do
    hook.update!(access_token: credentials.merge(expires_at: 30.seconds.from_now.to_i).to_json)
    request = stub_request(:post, 'https://api.stripe.com/v1/oauth/token')
              .with(body: hash_including('grant_type' => 'refresh_token', 'refresh_token' => 'existing-refresh'))
              .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                         body: { access_token: 'new-access', refresh_token: 'new-refresh', token_type: 'bearer' }.to_json)
    expect(connection.api_token).to eq('new-access')
    expect(JSON.parse(hook.reload.access_token)).to include('refresh_token' => 'new-refresh')
    expect(connection.api_token).to eq('new-access')
    expect(request).to have_been_requested.once
  end

  it 'preserves credentials when refresh fails' do
    hook.update!(access_token: credentials.merge(expires_at: 1.minute.ago.to_i).to_json)
    original = hook.access_token
    stub_request(:post, 'https://api.stripe.com/v1/oauth/token').to_return(status: 400, body: '{"error":"invalid_grant"}')
    expect { connection.api_token }.to raise_error(OAuth2::Error)
    expect(hook.reload.access_token).to eq(original)
  end

  it 'refreshes live connections using the live developer key and preserves their environment' do
    allow(GlobalConfig).to receive(:get_value).with('STRIPE_APP_SECRET_KEY').and_return('sk_live_app')
    hook.update!(settings: { 'livemode' => true }, access_token: credentials.merge(expires_at: 1.minute.ago.to_i).to_json)
    request = stub_request(:post, 'https://api.stripe.com/v1/oauth/token')
              .with(basic_auth: ['sk_live_app', ''])
              .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                         body: { access_token: 'live-access', refresh_token: 'live-refresh', token_type: 'bearer' }.to_json)
    expect(connection.api_token).to eq('live-access')
    expect(hook.reload.settings).to include('livemode' => true)
    expect(request).to have_been_requested.once
  end

  it 'does not refresh legacy sandbox connections using a live key' do
    allow(GlobalConfig).to receive(:get_value).with('STRIPE_APP_SECRET_KEY').and_return('sk_live_app')
    hook.update!(access_token: credentials.merge(expires_at: 1.minute.ago.to_i).to_json)
    expect { connection.api_token }.to raise_error(Integrations::Stripe::Connection::ReauthorizationRequired, /environment/)
    expect(WebMock).not_to have_requested(:post, 'https://api.stripe.com/v1/oauth/token')
    expect(JSON.parse(hook.reload.access_token)).to include('refresh_token' => 'existing-refresh')
  end

  it 'encrypts both tokens at rest' do
    skip 'Encryption keys are required for this check' unless Chatwoot.encryption_configured?
    token = OAuth2::AccessToken.new(Integrations::Stripe::Oauth.client, 'a' * 128, refresh_token: 'r' * 128)
    connection.store_token!(token)
    expect(JSON.parse(hook.reload.access_token)).to include('access_token' => 'a' * 128, 'refresh_token' => 'r' * 128)
    expect(hook.access_token_before_type_cast).not_to include('a' * 128, 'r' * 128)
    hook.update!(access_token: credentials.to_json)
    expect(hook.reload.access_token_before_type_cast).not_to include('existing-access', 'existing-refresh')
    expect(JSON.parse(hook.access_token)).to include('access_token' => 'existing-access', 'refresh_token' => 'existing-refresh')
  end

  describe '#usable?' do
    before do
      allow(Integrations::Stripe::Oauth).to receive(:configured?).and_return(true)
    end

    after { hook.reauthorized! }

    it 'is true when enabled, authorized, and matching the configured environment' do
      expect(connection).to be_usable
    end

    it 'is false when disabled, awaiting reauthorization, or in the wrong environment' do
      hook.prompt_reauthorization!
      expect(connection).not_to be_usable

      hook.reauthorized!
      allow(GlobalConfig).to receive(:get_value).with('STRIPE_APP_SECRET_KEY').and_return('sk_live_app')
      expect(connection).not_to be_usable

      allow(GlobalConfig).to receive(:get_value).with('STRIPE_APP_SECRET_KEY').and_return('sk_test_app')
      hook.disable
      expect(connection).not_to be_usable
    end
  end

  describe '#prompt_reauthorization_if_needed' do
    after { hook.reauthorized! }

    it 'prompts reauthorization for invalid_grant and authentication errors, and ignores transient errors' do
      oauth_error = ->(code) { OAuth2::Error.allocate.tap { |err| err.instance_variable_set(:@code, code) } }

      expect(connection.prompt_reauthorization_if_needed(oauth_error.call('temporarily_unavailable'))).to be(false)
      expect(hook).not_to be_reauthorization_required

      expect(connection.prompt_reauthorization_if_needed(oauth_error.call('invalid_grant'))).to be(true)
      expect(hook).to be_reauthorization_required

      hook.reauthorized!
      expect(connection.prompt_reauthorization_if_needed(Stripe::AuthenticationError.new('expired'))).to be(true)
      expect(hook).to be_reauthorization_required
    end
  end
end
