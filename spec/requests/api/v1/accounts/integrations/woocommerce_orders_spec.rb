require 'rails_helper'

RSpec.describe 'WooCommerce orders API', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:contact) { create(:contact, account: account, email: 'customer@example.com', phone_number: '+972552611696') }
  let(:path) { "/api/v1/accounts/#{account.id}/integrations/woocommerce/orders" }

  before do
    account.enable_features!('woocommerce_integration')
    create(:integrations_hook, :woocommerce, account: account)
  end

  it 'returns grouped store orders for an authenticated agent' do
    payload = [{ id: 1, name: 'BuyShop', store_url: 'https://buyshop.co.il', error: nil, orders: [] }]
    allow(WooCommerce::AccountOrderLookup).to receive(:new).and_return(instance_double(WooCommerce::AccountOrderLookup, perform: payload))

    get path, params: { contact_id: contact.id }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:success)
    expect(response.parsed_body['stores']).to eq(JSON.parse(payload.to_json))
  end

  it 'returns an error when the contact has no email or phone' do
    blank_contact = create(:contact, account: account, email: nil, phone_number: nil)

    get path, params: { contact_id: blank_contact.id }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
  end
end
