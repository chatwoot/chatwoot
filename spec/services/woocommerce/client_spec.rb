require 'rails_helper'

RSpec.describe WooCommerce::Client do
  let(:account) { create(:account) }
  let(:hook) do
    instance_double(
      Integrations::Hook,
      access_token: 'cs_secret',
      settings: { 'store_url' => 'https://buyshop.co.il', 'consumer_key' => 'ck_key' }
    )
  end

  it 'requests WooCommerce with HTTP basic auth' do
    expect(SafeFetch).to receive(:fetch).with(
      'https://buyshop.co.il/wp-json/wc/v3/orders?per_page=1',
      hash_including(
        http_basic_authentication: %w[ck_key cs_secret],
        allowed_content_types: ['application/json']
      )
    ).and_yield(SafeFetch::Result.new(tempfile: StringIO.new('[]'), filename: 'orders.json', content_type: 'application/json'))

    expect(described_class.new(hook: hook).verify_credentials!).to be(true)
  end

  it 'raises a client error when SafeFetch fails' do
    allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError, '401 Unauthorized')

    expect { described_class.new(hook: hook).verify_credentials! }.to raise_error(WooCommerce::Client::Error, '401 Unauthorized')
  end
end
