require 'rails_helper'

describe Enterprise::Billing::AutomaticTaxService do
  subject(:service) { described_class.new(customer: customer) }

  let(:tax_status) { 'not_collecting' }
  let(:customer) { Stripe::Customer.construct_from(id: 'cus_123', tax: { automatic_tax: tax_status }) }
  let(:subscriptions) do
    [
      { id: 'sub_active', object: 'subscription', status: 'active', automatic_tax: { enabled: false } },
      { id: 'sub_taxed', object: 'subscription', status: 'active', automatic_tax: { enabled: true } },
      { id: 'sub_past_due', object: 'subscription', status: 'past_due', automatic_tax: { enabled: false } }
    ]
  end

  before do
    allow(Stripe::Subscription).to receive(:list).with(customer: 'cus_123', limit: 100)
                                                 .and_return(Stripe::ListObject.construct_from(data: subscriptions))
    allow(Stripe::Subscription).to receive(:update)
  end

  describe '#enabled?' do
    it 'is on for a customer Stripe places where we collect, or where we do not collect yet' do
      expect(described_class.new(customer: Stripe::Customer.construct_from(id: 'cus_1', tax: { automatic_tax: 'supported' }))).to be_enabled
      expect(service).to be_enabled
    end

    it 'is off for a customer Stripe cannot place' do
      %w[unrecognized_location failed].each do |status|
        expect(described_class.new(customer: Stripe::Customer.construct_from(id: 'cus_1', tax: { automatic_tax: status }))).not_to be_enabled
      end
      expect(described_class.new(customer: Stripe::Customer.construct_from(id: 'cus_1'))).not_to be_enabled
    end
  end

  describe '#enable_on_subscriptions' do
    it 'turns tax on for every subscription that does not have it, including a past-due one' do
      service.enable_on_subscriptions

      expect(Stripe::Subscription).to have_received(:update).twice
      expect(Stripe::Subscription).to have_received(:update).with('sub_active', automatic_tax: { enabled: true })
      expect(Stripe::Subscription).to have_received(:update).with('sub_past_due', automatic_tax: { enabled: true })
    end

    context 'when Stripe cannot place the customer' do
      let(:tax_status) { 'unrecognized_location' }

      it 'leaves the subscriptions alone' do
        service.enable_on_subscriptions

        expect(Stripe::Subscription).not_to have_received(:list)
        expect(Stripe::Subscription).not_to have_received(:update)
      end
    end
  end
end
