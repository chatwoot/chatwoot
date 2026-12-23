require 'rails_helper'

describe Enterprise::Billing::TopupCheckoutService do
  subject(:service) { described_class.new(account: account) }

  let(:account) { create(:account) }
  let(:stripe_customer_id) { 'cus_test123' }
  let(:tax_status) { 'unrecognized_location' }
  let(:stripe_customer) do
    Stripe::Customer.construct_from(
      id: stripe_customer_id, invoice_settings: { default_payment_method: 'pm_test' }, default_source: nil, tax: { automatic_tax: tax_status }
    )
  end
  let(:stripe_invoice) { Struct.new(:id).new('inv_test123') }

  before do
    create(:installation_config, name: 'CHATWOOT_CLOUD_PLANS', value: [
             { 'name' => 'Hacker', 'product_id' => ['prod_hacker'], 'price_ids' => ['price_hacker'] },
             { 'name' => 'Business', 'product_id' => ['prod_business'], 'price_ids' => ['price_business'] }
           ])

    create(:installation_config, name: 'CAPTAIN_TOPUP_OPTIONS', value: {
             'usd' => [
               { 'credits' => 1000, 'amount' => 20.0 },
               { 'credits' => 2500, 'amount' => 50.0 },
               { 'credits' => 6000, 'amount' => 100.0 },
               { 'credits' => 12_000, 'amount' => 200.0 }
             ]
           })

    account.update!(
      custom_attributes: { plan_name: 'Business', stripe_customer_id: stripe_customer_id },
      limits: { 'captain_responses' => 500 }
    )

    allow(Stripe::Customer).to receive(:retrieve).with({ id: stripe_customer_id, expand: ['tax'] }).and_return(stripe_customer)
    allow(Stripe::Invoice).to receive(:create).and_return(stripe_invoice)
    allow(Stripe::InvoiceItem).to receive(:create)
    allow(Stripe::Invoice).to receive(:finalize_invoice)
    allow(Stripe::Invoice).to receive(:retrieve).and_return(Struct.new(:status).new('open'))
    allow(Stripe::Invoice).to receive(:pay)
    allow(Stripe::Billing::CreditGrant).to receive(:create)
  end

  describe '#create_checkout_session' do
    it 'successfully processes topup and returns correct response' do
      result = service.create_checkout_session(credits: 1000)

      expect(result[:credits]).to eq(1000)
      expect(result[:amount]).to eq(20.0)
      expect(result[:currency]).to eq('usd')
    end

    it 'updates account limits after successful topup' do
      service.create_checkout_session(credits: 1000)

      expect(account.reload.limits['captain_responses']).to eq(1500)
    end

    it 'raises error for invalid credits' do
      expect { service.create_checkout_session(credits: 500) }.to raise_error do |error|
        expect(error.class.name).to eq('Enterprise::Billing::TopupCheckoutService::Error')
        expect(error.message).to eq(I18n.t('errors.topup.invalid_option'))
      end
    end

    it 'raises error when account is on free plan' do
      account.update!(custom_attributes: { plan_name: 'Hacker', stripe_customer_id: stripe_customer_id })

      expect { service.create_checkout_session(credits: 1000) }.to raise_error do |error|
        expect(error.class.name).to eq('Enterprise::Billing::TopupCheckoutService::Error')
        expect(error.message).to eq(I18n.t('errors.topup.plan_not_eligible'))
      end
    end

    it 'raises error while the first payment after a trial is past due' do
      account.update!(custom_attributes: account.custom_attributes.merge('subscription_status' => 'past_due', 'trial_started_at' => 1.day.ago))

      expect { service.create_checkout_session(credits: 1000) }.to raise_error do |error|
        expect(error.class.name).to eq('Enterprise::Billing::TopupCheckoutService::Error')
        expect(error.message).to eq(I18n.t('errors.topup.plan_not_eligible'))
      end
      expect(Stripe::Invoice).not_to have_received(:create)
    end

    it 'raises error while the subscription is trialing' do
      account.update!(custom_attributes: account.custom_attributes.merge('subscription_status' => 'trialing'))

      expect { service.create_checkout_session(credits: 1000) }.to raise_error do |error|
        expect(error.class.name).to eq('Enterprise::Billing::TopupCheckoutService::Error')
        expect(error.message).to eq(I18n.t('errors.topup.plan_not_eligible'))
      end
      expect(Stripe::Invoice).not_to have_received(:create)
    end

    it 'charges without tax when Stripe cannot place the customer' do
      service.create_checkout_session(credits: 1000)

      expect(Stripe::Invoice).to have_received(:create).with(hash_including(automatic_tax: { enabled: false }))
    end

    context 'when Stripe can place the customer' do
      let(:tax_status) { 'supported' }

      it 'adds tax on top of the top-up price' do
        service.create_checkout_session(credits: 1000)

        expect(Stripe::Invoice).to have_received(:create).with(hash_including(automatic_tax: { enabled: true }))
        expect(Stripe::InvoiceItem).to have_received(:create).with(hash_including(amount: 2000, tax_behavior: 'exclusive'))
      end
    end

    it 'charges tax when setting the attached card as default lets Stripe place the customer' do
      without_default_card = Stripe::Customer.construct_from(
        id: stripe_customer_id, invoice_settings: { default_payment_method: nil }, default_source: nil,
        tax: { automatic_tax: 'unrecognized_location' }
      )
      allow(Stripe::Customer).to receive(:retrieve).and_return(without_default_card)
      allow(Stripe::PaymentMethod).to receive(:list).and_return(Stripe::ListObject.construct_from(data: [{ id: 'pm_attached' }]))
      allow(Stripe::Customer).to receive(:update)
        .with(stripe_customer_id, { invoice_settings: { default_payment_method: 'pm_attached' }, expand: ['tax'] })
        .and_return(Stripe::Customer.construct_from(id: stripe_customer_id, tax: { automatic_tax: 'supported' }))

      service.create_checkout_session(credits: 1000)

      expect(Stripe::Invoice).to have_received(:create).with(hash_including(automatic_tax: { enabled: true }))
    end

    it 'calls pay when invoice is open after finalization' do
      service.create_checkout_session(credits: 1000)

      expect(Stripe::Invoice).to have_received(:pay).with('inv_test123')
    end

    it 'skips pay when invoice is already paid via Stripe credits' do
      allow(Stripe::Invoice).to receive(:retrieve).and_return(Struct.new(:status).new('paid'))

      service.create_checkout_session(credits: 1000)

      expect(Stripe::Invoice).not_to have_received(:pay)
    end
  end
end
