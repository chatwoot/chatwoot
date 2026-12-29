require 'rails_helper'

RSpec.describe 'WooCommerce stores API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/integrations/woocommerce/stores" }
  let(:store_params) do
    { store: { name: 'BuyShop', store_url: 'https://buyshop.co.il', consumer_key: 'ck_key', consumer_secret: 'cs_secret' } }
  end

  before { account.enable_features!('woocommerce_integration') }

  def stub_credential_verification!(success: true)
    client = instance_double(WooCommerce::Client)
    if success
      allow(client).to receive(:verify_credentials!).and_return(true)
    else
      allow(client).to receive(:verify_credentials!).and_raise(WooCommerce::Client::Error, '401 Unauthorized')
    end
    allow(WooCommerce::Client).to receive(:new).and_return(client)
  end

  it 'lets an administrator connect a store after credential verification' do
    stub_credential_verification!

    post path,
         params: { store: { name: 'BuyShop', store_url: 'https://buyshop.co.il', consumer_key: 'ck_key', consumer_secret: 'cs_secret' } },
         headers: admin.create_new_auth_token,
         as: :json

    expect(response).to have_http_status(:success)
    expect(response.parsed_body['store']).to include('name' => 'BuyShop', 'store_url' => 'https://buyshop.co.il', 'consumer_key' => 'ck_key')
    expect(response.parsed_body.to_s).not_to include('cs_secret')
  end

  it 'rejects invalid credentials' do
    stub_credential_verification!(success: false)

    post path,
         params: { store: { name: 'BuyShop', store_url: 'https://buyshop.co.il', consumer_key: 'ck_key', consumer_secret: 'bad' } },
         headers: admin.create_new_auth_token,
         as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(account.hooks.where(app_id: 'woocommerce')).to be_empty
  end

  it 'forbids agents from connecting stores' do
    post path,
         params: { store: { name: 'BuyShop', store_url: 'https://buyshop.co.il', consumer_key: 'ck_key', consumer_secret: 'cs_secret' } },
         headers: agent.create_new_auth_token,
         as: :json

    expect(response).to have_http_status(:unauthorized)
  end

  it 'returns 404 when the WooCommerce feature is disabled' do
    account.disable_features!('woocommerce_integration')

    get path, headers: admin.create_new_auth_token
    expect(response).to have_http_status(:not_found)

    post path, params: store_params, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'lists connected stores without the consumer secret' do
    create(:integrations_hook, :woocommerce, account: account)

    get path, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:success)
    expect(response.parsed_body['stores']).to contain_exactly(
      include('name' => 'BuyShop', 'store_url' => 'https://buyshop.co.il', 'consumer_key' => 'ck_key')
    )
    expect(response.parsed_body.to_s).not_to include('cs_secret')
  end

  it 'forbids agents from listing, updating, or deleting stores' do
    hook = create(:integrations_hook, :woocommerce, account: account)
    headers = agent.create_new_auth_token

    get path, headers: headers
    expect(response).to have_http_status(:unauthorized)

    patch "#{path}/#{hook.id}", params: { store: { name: 'Other' } }, headers: headers, as: :json
    expect(response).to have_http_status(:unauthorized)

    delete "#{path}/#{hook.id}", headers: headers
    expect(response).to have_http_status(:unauthorized)
    expect(Integrations::Hook.exists?(hook.id)).to be true
  end

  it 'rejects invalid store URLs without saving' do
    stub_credential_verification!

    post path,
         params: { store: { name: 'BuyShop', store_url: 'ftp://buyshop.co.il', consumer_key: 'ck_key', consumer_secret: 'cs_secret' } },
         headers: admin.create_new_auth_token,
         as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(account.hooks.where(app_id: 'woocommerce')).to be_empty
  end

  it 'rejects a duplicate store URL on the same account' do
    create(:integrations_hook, :woocommerce, account: account)
    stub_credential_verification!

    post path,
         params: store_params,
         headers: admin.create_new_auth_token,
         as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(account.hooks.where(app_id: 'woocommerce').count).to eq(1)
  end

  it 'updates a store, keeping the existing secret when consumer_secret is blank' do
    hook = create(:integrations_hook, :woocommerce, account: account)
    stub_credential_verification!

    patch "#{path}/#{hook.id}",
          params: { store: { name: 'BuyShop IL', store_url: 'https://buyshop.co.il', consumer_key: 'ck_new' } },
          headers: admin.create_new_auth_token,
          as: :json

    expect(response).to have_http_status(:success)
    expect(response.parsed_body['store']).to include('name' => 'BuyShop IL', 'consumer_key' => 'ck_new')
    expect(response.parsed_body.to_s).not_to include('cs_secret')
    expect(hook.reload.access_token).to eq('cs_secret')
    expect(hook.settings['name']).to eq('BuyShop IL')
  end

  it 'does not persist a new secret when credential verification fails on update' do
    hook = create(:integrations_hook, :woocommerce, account: account)
    stub_credential_verification!(success: false)

    patch "#{path}/#{hook.id}",
          params: { store: { consumer_key: 'ck_new', consumer_secret: 'cs_new' } },
          headers: admin.create_new_auth_token,
          as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    hook.reload
    expect(hook.access_token).to eq('cs_secret')
    expect(hook.settings['consumer_key']).to eq('ck_key')
  end

  it 'disconnects only the requested store' do
    hook = create(:integrations_hook, :woocommerce, account: account)
    other = create(:integrations_hook, :woocommerce, account: account, reference_id: 'https://other.example.com',
                                                     settings: { 'name' => 'Other', 'store_url' => 'https://other.example.com',
                                                                 'consumer_key' => 'ck_other' })

    delete "#{path}/#{hook.id}", headers: admin.create_new_auth_token

    expect(response).to have_http_status(:ok)
    expect(Integrations::Hook.exists?(hook.id)).to be false
    expect(Integrations::Hook.exists?(other.id)).to be true
  end
end
