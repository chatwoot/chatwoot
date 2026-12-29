require 'rails_helper'

RSpec.describe WooCommerce::OrderLookup do
  let(:contact) { build(:contact, email: 'customer@example.com', phone_number: '+972552611696') }
  let(:hook) { instance_double(Integrations::Hook, id: 12, settings: { 'name' => 'BuyShop', 'store_url' => 'https://buyshop.co.il' }) }
  let(:client) { instance_double(WooCommerce::Client) }
  let(:order) do
    {
      'id' => 1234,
      'number' => '1234',
      'status' => 'processing',
      'date_created_gmt' => '2026-12-01T10:00:00',
      'total' => '199.00',
      'currency' => 'ILS',
      'billing' => { 'email' => 'customer@example.com', 'phone' => '0552611696' },
      'line_items' => [{ 'name' => 'Product name', 'quantity' => 1, 'total' => '199.00' }]
    }
  end

  before do
    allow(WooCommerce::Client).to receive(:new).with(hook: hook).and_return(client)
    allow(client).to receive(:get).and_return([])
  end

  def stub_customer_lookup(customers)
    allow(client).to receive(:get).with('/wp-json/wc/v3/customers', email: contact.email).and_return(customers)
  end

  def stub_customer_orders(customer_id, orders)
    allow(client).to receive(:get).with('/wp-json/wc/v3/orders', customer: customer_id, per_page: 50, orderby: 'date', order: 'desc')
                                  .and_return(orders)
  end

  def stub_search(term, orders)
    allow(client).to receive(:get).with('/wp-json/wc/v3/orders', search: term, per_page: 50, orderby: 'date', order: 'desc').and_return(orders)
  end

  it 'returns registered customer orders matched by email' do
    stub_customer_lookup([{ 'id' => 9 }])
    stub_customer_orders(9, [order])
    stub_search('customer@example.com', [])
    stub_search('+972552611696', [])

    result = described_class.new(hook: hook, contact: contact).perform

    expect(result.first).to include(
      id: 1234,
      number: '1234',
      status: 'processing',
      created_at: '2026-12-01T10:00:00Z',
      total: '199.00',
      currency: 'ILS',
      billing_email: 'customer@example.com',
      billing_phone: '0552611696',
      admin_url: 'https://buyshop.co.il/wp-admin/admin.php?page=wc-orders&action=edit&id=1234',
      line_items: [{ name: 'Product name', quantity: 1, total: '199.00' }]
    )
  end

  it 'emits unzoned WooCommerce GMT timestamps as UTC' do
    stub_customer_lookup([{ 'id' => 9 }])
    stub_customer_orders(9, [order])
    stub_search('customer@example.com', [])
    stub_search('+972552611696', [])

    result = described_class.new(hook: hook, contact: contact).perform

    expect(result.first[:created_at]).to eq('2026-12-01T10:00:00Z')
  end

  it 'includes guest orders matched by phone and drops unrelated search hits' do
    guest_order = order.merge('id' => 88, 'billing' => { 'email' => 'other@example.com', 'phone' => '0552611696' })
    unrelated = order.merge('id' => 99, 'billing' => { 'email' => 'nope@example.com', 'phone' => '0501111111' })
    stub_customer_lookup([])
    stub_search('customer@example.com', [])
    stub_search('+972552611696', [guest_order, unrelated])

    result = described_class.new(hook: hook, contact: contact).perform

    expect(result.map { |item| item[:id] }).to eq([88])
  end

  it 'finds guest orders billed in local form when the E.164 phone search returns nothing' do
    guest_order = order.merge('id' => 88, 'billing' => { 'email' => 'guest@example.com', 'phone' => '0552611696' })
    stub_customer_lookup([])
    stub_search('customer@example.com', [])
    stub_search('+972552611696', [])
    stub_search('0552611696', [guest_order])

    result = described_class.new(hook: hook, contact: contact).perform

    expect(result.map { |item| item[:id] }).to eq([88])
  end

  it 'includes guest orders matched by billing email' do
    guest_order = order.merge('id' => 77, 'billing' => { 'email' => 'customer@example.com', 'phone' => '' })
    stub_customer_lookup([])
    stub_search('customer@example.com', [guest_order])
    stub_search('+972552611696', [])

    result = described_class.new(hook: hook, contact: contact).perform

    expect(result.map { |item| item[:id] }).to eq([77])
  end

  it 'matches billing email case-insensitively' do
    cased_order = order.merge('billing' => { 'email' => 'Customer@Example.com', 'phone' => '' })
    stub_customer_lookup([])
    stub_search('customer@example.com', [cased_order])
    stub_search('+972552611696', [])

    result = described_class.new(hook: hook, contact: contact).perform

    expect(result.map { |item| item[:id] }).to eq([1234])
  end

  it 'drops customer-id orders whose billing does not match the contact' do
    mismatched = order.merge('id' => 55, 'billing' => { 'email' => 'other@example.com', 'phone' => '0501111111' })
    stub_customer_lookup([{ 'id' => 9 }])
    stub_customer_orders(9, [mismatched])
    stub_search('customer@example.com', [])
    stub_search('+972552611696', [])

    result = described_class.new(hook: hook, contact: contact).perform

    expect(result).to eq([])
  end

  it 'does not call WooCommerce when the contact has neither email nor phone' do
    blank_contact = build(:contact, email: nil, phone_number: nil)

    expect(client).not_to receive(:get)

    expect(described_class.new(hook: hook, contact: blank_contact).perform).to eq([])
  end

  it 'sorts merged matching orders newest first before applying the 50 cap' do
    older_orders = (1..50).map do |index|
      order.merge(
        'id' => index,
        'date_created_gmt' => Time.utc(2026, 1, 1, 0, index, 0).strftime('%Y-%m-%dT%H:%M:%S')
      )
    end
    newest = order.merge('id' => 999, 'date_created_gmt' => '2026-12-01T10:00:00')
    stub_customer_lookup([{ 'id' => 9 }])
    stub_customer_orders(9, older_orders)
    stub_search('customer@example.com', [newest])
    stub_search('+972552611696', [])

    result = described_class.new(hook: hook, contact: contact).perform

    expect(result.size).to eq(50)
    expect(result.first[:id]).to eq(999)
    expect(result.map { |item| item[:id] }).not_to include(1)
  end
end
