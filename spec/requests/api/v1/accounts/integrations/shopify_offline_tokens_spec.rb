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
  end

  it 'stores the expiry and encrypts the refresh token on installation' do
    install_from_shopify
    expect(response).to have_http_status(:ok)
    hook = account.hooks.find_by!(app_id: 'shopify')
    expect(hook.shopify_refresh_token).to eq('initial-refresh-token')
    expect(hook.read_attribute_before_type_cast(:shopify_refresh_token)).not_to include('initial-refresh-token')
    expect(hook.settings).not_to have_key('refresh_token')
    expect(hook.settings.fetch('access_token_expires_at')).to be_within(2).of(1.hour.from_now.to_i)
    expect(hook.settings.fetch('refresh_token_expires_at')).to be_within(2).of(90.days.from_now.to_i)
  end

  it 'loads the same order after rotating the expiring credentials' do
    install_from_shopify
    stub_order_lookup('initial-access-token')
    refreshed_lookup = stub_order_lookup('rotated-access-token')
    refresh = stub_refresh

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

  it 'keeps rotated credentials when the billing lookup fails and is retried' do
    install_from_shopify
    refresh = stub_refresh
    lookup = stub_admin_query(
      Shopify::ShopIdentity::QUERY, data: { shop: { id: 'gid://shopify/Shop/456', myshopifyDomain: shop } }
    )
    partner_client = instance_double(Shopify::PartnerClient)
    allow(Shopify::PartnerClient).to receive(:new).and_return(partner_client)
    allow(partner_client).to receive(:subscription_snapshot).and_raise(Shopify::PartnerClient::ProviderError, 'Shopify is unavailable')

    travel 2.hours do
      2.times do
        expect { Shopify::SubscriptionFetcher.new(account: account).perform(force: true) }
          .to raise_error(Shopify::PartnerClient::ProviderError, 'Shopify is unavailable')
        expect_rotated_credentials
      end
    end

    expect(refresh).to have_been_requested.once
    expect(lookup).to have_been_requested.twice
  end

  it 'keeps rotated credentials when Shopify rejects a storefront inbox save' do
    install_from_shopify
    allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
    plan = { 'name' => 'Shopify Basic', 'handle' => 'shopify-basic', 'features' => [], 'limits' => { 'agents' => 5, 'inboxes' => 1 } }
    create(:installation_config, name: 'CHATWOOT_SHOPIFY_PLANS', value: [plan], locked: true)
    account.update!(custom_attributes: account.custom_attributes.merge('plan_name' => plan.fetch('name')))
    inbox = create(:inbox, account: account)
    refresh = stub_refresh
    stub_storefront_installation
    update = stub_admin_query(Shopify::StorefrontWidget::SET_METAFIELD_MUTATION, errors: [{ message: 'Widget write failed' }])

    travel 2.hours do
      2.times do
        put "/api/v1/accounts/#{account.id}/integrations/shopify_storefront_widget", params: { inbox_id: inbox.id }, headers: headers, as: :json

        expect(response).to have_http_status(:bad_gateway)
        expect_rotated_credentials
      end
    end

    expect(refresh).to have_been_requested.once
    expect(update).to have_been_requested.twice
  end

  context 'with a store connected from Chatwoot' do
    let(:account) { create(:account) }

    before do
      create(
        :integrations_hook, :shopify,
        account: account, reference_id: shop,
        access_token: 'initial-access-token', shopify_refresh_token: 'initial-refresh-token',
        settings: {
          'installation_id' => SecureRandom.uuid, 'access_token_expires_at' => 1.hour.from_now.to_i,
          'refresh_token_expires_at' => 90.days.from_now.to_i
        }
      )
    end

    it 'keeps rotated credentials when Shopify rejects clearing the widget during disconnect' do
      refresh = stub_refresh
      stub_storefront_installation
      clear = stub_admin_query(Shopify::StorefrontWidget::DELETE_METAFIELD_MUTATION, errors: [{ message: 'Widget clear failed' }])

      travel 2.hours do
        2.times do
          delete path, headers: headers, as: :json

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body).to eq('error' => 'Shopify storefront widget request failed')
          expect_rotated_credentials
        end
      end

      expect(refresh).to have_been_requested.once
      expect(clear).to have_been_requested.twice
    end
  end

  def install_from_shopify
    allow(Redis::SecureStorage).to receive(:ensure_encryption_configured!)
    Redis::SecureStorage.set("shopify_oauth_state:#{state}", { shop: shop, pending_installation_generation: 0 }, 10.minutes)
    stub_install_exchange

    get shopify_callback_path, params: signed_callback_params
    pending_token = URI.decode_www_form(URI.parse(response.location).query.to_s).to_h.fetch('shopify_pending_install')
    post "#{path}/complete_install", params: { pending_install_token: pending_token }, headers: headers, as: :json
  ensure
    Redis::SecureStorage.delete("shopify_oauth_state:#{state}")
  end

  def signed_callback_params
    params = { code: 'synthetic-qa-code', state: state, shop: shop }
    signature = OpenSSL::HMAC.hexdigest('SHA256', secret, URI.encode_www_form(params.sort))
    params.merge(hmac: signature)
  end

  def stub_install_exchange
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
  end

  def stub_refresh
    stub_request(:post, oauth_url)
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
  end

  def stub_storefront_installation
    installation = { id: 'gid://shopify/AppInstallation/123', metafield: { id: 'gid://shopify/Metafield/456', value: 'website-token' } }
    stub_admin_query(Shopify::StorefrontWidget::INSTALLATION_QUERY, data: { currentAppInstallation: installation })
  end

  def stub_admin_query(query, response)
    stub_request(:post, graphql_url).with(headers: { 'X-Shopify-Access-Token' => 'rotated-access-token' }, body: hash_including(query: query))
                                    .to_return(body: response.to_json, headers: provider_headers)
  end

  def expect_rotated_credentials
    expect(account.hooks.find_by!(app_id: 'shopify')).to have_attributes(
      access_token: 'rotated-access-token', shopify_refresh_token: 'rotated-refresh-token'
    )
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
