require 'rails_helper'

describe Enterprise::Billing::AutomaticTaxService do
  let(:account) { create(:account, custom_attributes: { stripe_customer_id: 'cus_123' }) }

  before do
    untaxed = [{ id: 'sub_active', object: 'subscription' }, { id: 'sub_past_due', object: 'subscription' }]
    allow(Stripe::Subscription).to receive(:list).with(customer: 'cus_123', automatic_tax: { enabled: false })
                                                 .and_return(Stripe::ListObject.construct_from(data: untaxed))
    allow(Stripe::Subscription).to receive(:update)
  end

  def stub_tax_status(status)
    customer = Stripe::Customer.construct_from(id: 'cus_123', tax: { automatic_tax: status })
    allow(Stripe::Customer).to receive(:retrieve).with({ id: 'cus_123', expand: ['tax'] }).and_return(customer)
  end

  %w[supported not_collecting].each do |status|
    it "turns tax on for the untaxed subscriptions when the customer's tax status is #{status}" do
      stub_tax_status(status)

      described_class.new(account: account).perform

      expect(Stripe::Subscription).to have_received(:update).with('sub_active', automatic_tax: { enabled: true })
      expect(Stripe::Subscription).to have_received(:update).with('sub_past_due', automatic_tax: { enabled: true })
    end
  end

  %w[unrecognized_location failed].each do |status|
    it "leaves the subscriptions alone when the customer's tax status is #{status}" do
      stub_tax_status(status)

      described_class.new(account: account).perform

      expect(Stripe::Subscription).not_to have_received(:update)
    end
  end
end
