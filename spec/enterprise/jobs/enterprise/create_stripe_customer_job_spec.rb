require 'rails_helper'

RSpec.describe Enterprise::CreateStripeCustomerJob, type: :job do
  include ActiveJob::TestHelper
  subject(:job) { described_class.perform_later(account) }

  let(:account) { create(:account, custom_attributes: { 'is_creating_customer' => true }) }
  let(:create_stripe_customer_service) { instance_double(Enterprise::Billing::CreateStripeCustomerService) }

  before do
    allow(Enterprise::Billing::CreateStripeCustomerService)
      .to receive(:new)
      .with(account: account)
      .and_return(create_stripe_customer_service)
  end

  it 'queues the job' do
    expect { job }.to have_enqueued_job(described_class)
      .with(account)
      .on_queue('default')
  end

  it 'broadcasts the billing update once the customer is set up' do
    allow(create_stripe_customer_service).to receive(:perform).and_return(true)

    expect { described_class.perform_now(account) }
      .to have_enqueued_job(ActionCableBroadcastJob)
      .with(["account_#{account.id}"], 'account.billing_updated', { account_id: account.id })
    expect(account.reload.custom_attributes).not_to have_key('is_creating_customer')
  end

  it 'does not broadcast when billing was not set up' do
    allow(create_stripe_customer_service).to receive(:perform).and_return(false)

    expect { described_class.perform_now(account) }.not_to have_enqueued_job(ActionCableBroadcastJob)
  end

  it 'clears the creating flag without broadcasting when setup fails' do
    allow(create_stripe_customer_service).to receive(:perform).and_raise(Stripe::APIConnectionError)

    expect { described_class.perform_now(account) }.to raise_error(Stripe::APIConnectionError)
    expect(ActionCableBroadcastJob).not_to have_been_enqueued
    expect(account.reload.custom_attributes).not_to have_key('is_creating_customer')
  end
end
