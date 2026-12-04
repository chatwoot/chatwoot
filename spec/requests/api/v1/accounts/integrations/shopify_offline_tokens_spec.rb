require 'rails_helper'

RSpec.describe 'Public Shopify offline token lifecycle', type: :request do
  include_context 'with Shopify credential encryption'

  let(:account) { create(:account, internal_attributes: { billing_provider: 'shopify', signup_source: 'shopify' }) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:headers) { admin.create_new_auth_token }
  let(:scope) { Shopify::IntegrationHelper::REQUIRED_SCOPES.join(',') }
  let(:contact) { create(:contact, account: account, email: 'token-probe@example.com') }
  let(:shop) { "token-probe-#{SecureRandom.hex(6)}.myshopify.com" }
  let(:oauth_url) { "https://#{shop}/admin/oauth/access_token" }
  let(:graphql_url) { "https://#{shop}/admin/api/#{Shopify::ApiContext::API_VERSION}/graphql.json" }
  let(:secret) { 'synthetic-qa-client-secret' }
  let(:state) { SecureRandom.hex(16) }
  let(:path) { "/api/v1/accounts/#{account.id}/integrations/shopify" }
  let(:provider_headers) { { 'Content-Type' => 'application/json' } }

  before do
    account.enable_features!('shopify_integration')
    InstallationConfig.where(name: 'ENABLE_SHOPIFY_INTEGRATION').first_or_initialize.update!(value: true)
    allow(GlobalConfigService).to receive(:load).and_call_original
    allow(GlobalConfigService).to receive(:load).with('SHOPIFY_CLIENT_ID', nil).and_return('synthetic-qa-client-id')
    allow(GlobalConfigService).to receive(:load).with('SHOPIFY_CLIENT_SECRET', nil).and_return(secret)
    allow(Redis::SecureStorage).to receive(:ensure_encryption_configured!)
    Redis::SecureStorage.set("shopify_oauth_state:#{state}", { shop: shop, pending_installation_generation: 0 }, 10.minutes)

    stub_request(:post, oauth_url)
      .with(body: hash_including('grant_type' => 'authorization_code', 'expiring' => '1',
                                 'client_id' => 'synthetic-qa-client-id', 'client_secret' => secret))
      .to_return(
        headers: provider_headers,
        body: {
          access_token: 'initial-access-token', refresh_token: 'initial-refresh-token',
          expires_in: 3600, refresh_token_expires_in: 7_776_000, scope: scope
        }.to_json
      )

    callback_params = { code: 'synthetic-qa-code', state: state, shop: shop }
    callback_params[:hmac] = OpenSSL::HMAC.hexdigest('SHA256', secret, URI.encode_www_form(callback_params.sort))
    get shopify_callback_path, params: callback_params
    pending_token = URI.decode_www_form(URI.parse(response.location).query.to_s).to_h.fetch('shopify_pending_install')
    post "#{path}/complete_install", params: { pending_install_token: pending_token }, headers: headers, as: :json
  end

  after { Redis::SecureStorage.delete("shopify_oauth_state:#{state}") }

  it 'stores the expiry and encrypts the refresh token on installation' do
    expect(response).to have_http_status(:ok)
    hook = account.hooks.find_by!(app_id: 'shopify')
    expect(hook.shopify_refresh_token).to eq('initial-refresh-token')
    expect(hook.read_attribute_before_type_cast(:shopify_refresh_token)).not_to include('initial-refresh-token')
    expect(hook.settings).not_to have_key('refresh_token')
    expect(hook.settings.fetch('access_token_expires_at')).to be_within(2).of(1.hour.from_now.to_i)
    expect(hook.settings.fetch('refresh_token_expires_at')).to be_within(2).of(90.days.from_now.to_i)
  end

  it 'loads the same order after rotating the expiring credentials' do
    stub_order_lookup('initial-access-token')
    refreshed_lookup = stub_order_lookup('rotated-access-token')
    refresh = stub_request(:post, oauth_url)
              .with(body: {
                      client_id: 'synthetic-qa-client-id', client_secret: secret,
                      grant_type: 'refresh_token', refresh_token: 'initial-refresh-token'
                    })
              .to_return(
                headers: provider_headers,
                body: {
                  access_token: 'rotated-access-token', refresh_token: 'rotated-refresh-token',
                  expires_in: 1800, refresh_token_expires_in: 86_400, scope: scope
                }.to_json
              )

    get "#{path}/orders", params: { contact_id: contact.id }, headers: headers, as: :json
    expect(response.parsed_body.fetch('orders').sole.fetch('id')).to eq(456)
    expect(refresh).not_to have_been_requested

    travel 2.hours do
      2.times { get "#{path}/orders", params: { contact_id: contact.id }, headers: headers, as: :json }

      expect(response.parsed_body.fetch('orders').sole.fetch('id')).to eq(456)
      expect(refresh).to have_been_requested.once
      expect(refreshed_lookup).to have_been_requested.twice
      expect(account.hooks.find_by!(app_id: 'shopify')).to have_attributes(
        access_token: 'rotated-access-token',
        shopify_refresh_token: 'rotated-refresh-token',
        settings: include('access_token_expires_at' => 30.minutes.from_now.to_i, 'refresh_token_expires_at' => 1.day.from_now.to_i)
      )
    end
  end

  def stub_order_lookup(access_token)
    order = {
      legacyResourceId: '456', email: 'token-probe@example.com', createdAt: '2026-11-01T12:00:00Z',
      displayFinancialStatus: 'PAID', displayFulfillmentStatus: 'FULFILLED',
      totalPriceSet: { shopMoney: { amount: '100.00', currencyCode: 'USD' } }
    }
    response = { data: { customers: { nodes: [{ orders: { nodes: [order] } }] } } }
    stub_request(:post, graphql_url).with(headers: { 'X-Shopify-Access-Token' => access_token })
                                    .to_return(body: response.to_json, headers: provider_headers)
  end
end
