require 'rails_helper'

RSpec.describe Captain::Stripe::Billing do
  let(:session) { instance_double(Captain::Stripe::Session, customer_ids: ['cus_jane'], options: { api_key: 'token' }) }
  let(:billing) { described_class.new(session) }

  describe '#subscriptions' do
    let(:subscription) do
      Stripe::Subscription.construct_from(
        id: 'sub_1',
        status: 'active',
        current_period_end: 1_790_000_000,
        items: {
          data: [
            {
              quantity: 2,
              price: {
                product: 'prod_pro',
                nickname: 'Legacy Nickname',
                unit_amount: nil,
                unit_amount_decimal: '4900.5',
                currency: 'usd',
                recurring: { interval: 'month', interval_count: 1 }
              }
            }
          ]
        }
      )
    end

    before do
      allow(Stripe::Subscription).to receive(:list).and_return(Stripe::ListObject.construct_from(data: [subscription]))
    end

    it 'uses product name, unit_amount_decimal, and subscription current_period_end fallback' do
      product = Stripe::Product.construct_from(id: 'prod_pro', name: 'Support Pro')
      allow(Stripe::Product).to receive(:list).with({ ids: ['prod_pro'], limit: 100 }, { api_key: 'token' })
                                              .and_return(Stripe::ListObject.construct_from(data: [product]))

      result = billing.subscriptions
      item = result[:subscriptions].first[:items].first
      expect(result[:has_more]).to be(false)
      expect(item).to include(
        plan: 'Support Pro',
        quantity: 2,
        unit_price: '49.005 USD',
        billed_every: '1 month',
        current_period_ends_on: Time.zone.at(1_790_000_000).to_date.iso8601
      )
    end

    it 'falls back to price nickname when product_read permission is missing' do
      allow(Stripe::Product).to receive(:list).and_raise(Stripe::PermissionError.new('Missing product_read'))

      item = billing.subscriptions[:subscriptions].first[:items].first
      expect(item[:plan]).to eq('Legacy Nickname')
    end

    it 'omits raw Stripe subscription IDs from the returned subscription payload' do
      allow(Stripe::Product).to receive(:list).and_return(Stripe::ListObject.construct_from(data: []))

      expect(billing.subscriptions[:subscriptions].first).not_to have_key(:subscription_id)
    end

    it 'surfaces an older active subscription ahead of ten newer canceled ones and preserves truncation flags' do
      active_with_more_items = Stripe::Subscription.construct_from(
        id: 'sub_active_old',
        status: 'active',
        current_period_end: 1_790_000_000,
        items: {
          has_more: true,
          data: [
            {
              quantity: 1,
              price: { product: 'prod_pro', nickname: 'Pro', unit_amount: 2000, currency: 'usd',
                       recurring: { interval: 'month', interval_count: 1 } }
            }
          ]
        }
      )
      canceled = Array.new(10) do |idx|
        Stripe::Subscription.construct_from(
          id: "sub_canceled_#{idx}",
          status: 'canceled',
          canceled_at: 1_790_000_000 + idx,
          items: { data: [] }
        )
      end

      allow(Stripe::Subscription).to receive(:list).with({ customer: 'cus_jane', limit: 10 }, { api_key: 'token' })
                                                   .and_return(Stripe::ListObject.construct_from(data: [active_with_more_items], has_more: false))
      allow(Stripe::Subscription).to receive(:list).with({ customer: 'cus_jane', status: 'all', limit: 10 }, { api_key: 'token' })
                                                   .and_return(Stripe::ListObject.construct_from(data: canceled, has_more: true))
      allow(Stripe::Product).to receive(:list).and_return(Stripe::ListObject.construct_from(data: []))

      result = billing.subscriptions
      expect(result[:has_more]).to be(true)
      expect(result[:subscriptions].size).to eq(10)
      expect(result[:subscriptions].first).to include(status: 'active', items_truncated: true)
    end
  end

  describe '#payments and #invoices' do
    let(:charge) do
      Stripe::Charge.construct_from(id: 'ch_123', status: 'succeeded', amount: 1200, amount_refunded: 0, currency: 'usd',
                                    refunded: false, disputed: false, created: 1_790_000_000, description: 'Extra seat')
    end
    let(:invoice) do
      Stripe::Invoice.construct_from(id: 'in_123', number: 'INV-001', status: 'open', total: 10_000, amount_due: 10_000,
                                     amount_paid: 4000, amount_remaining: 6000, currency: 'usd', created: 1_790_000_000,
                                     hosted_invoice_url: 'https://invoice.stripe.com/i/secret-marker-123')
    end

    it 'omits payment_id when include_id is false and returns invoice amounts without raw invoice IDs or private hosted URLs' do
      allow(Stripe::Charge).to receive(:list).and_return(Stripe::ListObject.construct_from(data: [charge]))
      allow(Stripe::Invoice).to receive(:list).and_return(Stripe::ListObject.construct_from(data: [invoice]))

      expect(billing.payments(include_id: false).first).not_to have_key(:payment_id)
      expect(billing.payments(include_id: true).first[:payment_id]).to eq('ch_123')
      expect(billing.invoices.first).not_to have_key(:invoice_id)
      expect(billing.invoices.first).not_to have_key(:invoice_url)
      expect(billing.invoices.first.to_json).not_to include('secret-marker-123')
      expect(billing.invoices.first).to include(
        number: 'INV-001', total: '100.00 USD', amount_due: '100.00 USD',
        amount_paid: '40.00 USD', amount_remaining: '60.00 USD'
      )
    end

    it 'distinguishes uncaptured holds, partial captures, full captures, and failed attempts using created_on' do
      charges = [
        Stripe::Charge.construct_from(id: 'ch_hold', status: 'succeeded', amount: 10_000, amount_captured: 0, captured: false,
                                      amount_refunded: 0, currency: 'usd', refunded: false, disputed: false, created: 1_790_000_000),
        Stripe::Charge.construct_from(id: 'ch_partial', status: 'succeeded', amount: 10_000, amount_captured: 4000, captured: true,
                                      amount_refunded: 0, currency: 'usd', refunded: false, disputed: false, created: 1_790_000_000),
        Stripe::Charge.construct_from(id: 'ch_full', status: 'succeeded', amount: 10_000, amount_captured: 10_000, captured: true,
                                      amount_refunded: 0, currency: 'usd', refunded: false, disputed: false, created: 1_790_000_000),
        Stripe::Charge.construct_from(id: 'ch_fail', status: 'failed', amount: 10_000, amount_captured: 0, captured: false,
                                      amount_refunded: 0, currency: 'usd', refunded: false, disputed: false, created: 1_790_000_000,
                                      failure_message: 'Card declined')
      ]
      allow(Stripe::Charge).to receive(:list).and_return(Stripe::ListObject.construct_from(data: charges))

      results = billing.payments(include_id: true)
      expect(results[0]).to include(amount: '100.00 USD', captured_amount: '0.00 USD', captured: false, created_on: '2026-09-21')
      expect(results[1]).to include(amount: '100.00 USD', captured_amount: '40.00 USD', captured: true)
      expect(results[2]).to include(amount: '100.00 USD', captured_amount: '100.00 USD', captured: true)
      expect(results[3]).to include(status: 'failed', captured_amount: '0.00 USD', captured: false, failure_message: 'Card declined')
      expect(results).to all(satisfy { |payment| !payment.key?(:paid_on) && payment.key?(:created_on) })
    end
  end
end
