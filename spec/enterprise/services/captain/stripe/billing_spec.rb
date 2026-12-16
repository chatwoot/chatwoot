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

      item = billing.subscriptions.first[:items].first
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

      item = billing.subscriptions.first[:items].first
      expect(item[:plan]).to eq('Legacy Nickname')
    end

    it 'omits raw Stripe subscription IDs from the returned subscription payload' do
      allow(Stripe::Product).to receive(:list).and_return(Stripe::ListObject.construct_from(data: []))

      expect(billing.subscriptions.first).not_to have_key(:subscription_id)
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
                                     hosted_invoice_url: 'https://invoice.stripe.com/i/123')
    end

    it 'omits payment_id when include_id is false and returns invoice amounts without raw invoice IDs' do
      allow(Stripe::Charge).to receive(:list).and_return(Stripe::ListObject.construct_from(data: [charge]))
      allow(Stripe::Invoice).to receive(:list).and_return(Stripe::ListObject.construct_from(data: [invoice]))

      expect(billing.payments(include_id: false).first).not_to have_key(:payment_id)
      expect(billing.payments(include_id: true).first[:payment_id]).to eq('ch_123')
      expect(billing.invoices.first).not_to have_key(:invoice_id)
      expect(billing.invoices.first).to include(
        number: 'INV-001', total: '100.00 USD', amount_due: '100.00 USD',
        amount_paid: '40.00 USD', amount_remaining: '60.00 USD'
      )
    end
  end
end
