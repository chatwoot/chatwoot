require 'rails_helper'

RSpec.describe WooCommerce::AccountOrderLookup do
  let(:account) do
    create(:account).tap { |record| record.enable_features!('woocommerce_integration') }
  end
  let(:contact) { create(:contact, account: account, email: 'customer@example.com') }
  let!(:ok_hook) { create(:integrations_hook, :woocommerce, account: account, reference_id: 'https://buyshop.co.il') }
  let!(:failing_hook) do
    create(
      :integrations_hook,
      :woocommerce,
      account: account,
      reference_id: 'https://other-store.example',
      settings: { 'name' => 'Other', 'store_url' => 'https://other-store.example', 'consumer_key' => 'ck_other' }
    )
  end

  it 'keeps successful store orders when another store fails' do
    allow(WooCommerce::OrderLookup).to receive(:new).with(hook: ok_hook, contact: contact).and_return(
      instance_double(WooCommerce::OrderLookup, perform: [{ id: 1 }])
    )
    allow(WooCommerce::OrderLookup).to receive(:new).with(hook: failing_hook, contact: contact).and_raise(
      WooCommerce::Client::Error, 'timed out'
    )

    result = described_class.new(account: account, contact: contact).perform

    expect(result).to contain_exactly(
      hash_including(
        id: ok_hook.id,
        name: 'BuyShop',
        store_url: 'https://buyshop.co.il',
        error: nil,
        orders: [{ id: 1 }]
      ),
      hash_including(id: failing_hook.id, name: 'Other', error: 'timed out', orders: [])
    )
  end

  it 'excludes disabled hooks' do
    create(
      :integrations_hook,
      :woocommerce,
      account: account,
      status: :disabled,
      reference_id: 'https://disabled.example',
      settings: { 'name' => 'Disabled', 'store_url' => 'https://disabled.example', 'consumer_key' => 'ck_disabled' }
    )
    allow(WooCommerce::OrderLookup).to receive(:new).with(hook: ok_hook, contact: contact).and_return(
      instance_double(WooCommerce::OrderLookup, perform: [{ id: 1 }])
    )
    allow(WooCommerce::OrderLookup).to receive(:new).with(hook: failing_hook, contact: contact).and_return(
      instance_double(WooCommerce::OrderLookup, perform: [])
    )

    result = described_class.new(account: account, contact: contact).perform

    expect(result.map { |store| store[:id] }).to contain_exactly(ok_hook.id, failing_hook.id)
  end
end
