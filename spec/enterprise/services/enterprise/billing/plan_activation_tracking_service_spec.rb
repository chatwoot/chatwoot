require 'rails_helper'

describe Enterprise::Billing::PlanActivationTrackingService do
  let(:account) { create(:account) }
  let(:conversion_service) { instance_double(Internal::Accounts::CloudPlanActivationConversionService, perform: nil) }
  let(:prices) do
    {
      hacker: { id: 'price_hacker', product: 'prod_hacker', amount: 0, currency: 'usd' },
      startups: { id: 'price_startups', product: 'prod_startups', amount: 1900, currency: 'usd' },
      business: { id: 'price_business', product: 'prod_business', amount: 3900, currency: 'usd' }
    }
  end

  def track(plan, status:, previous:, trial_converted: false)
    event = Stripe::Event.construct_from(
      type: 'customer.subscription.updated', created: 1_763_000_000,
      data: { object: { id: 'sub_123', status: status, quantity: 2, plan: prices.fetch(plan) }, previous_attributes: previous }
    )
    described_class.new(event: event, account: account, trial_converted: trial_converted).perform
  end

  before do
    create(:installation_config, name: 'CHATWOOT_CLOUD_PLANS', value: [
             { 'name' => 'Hacker', 'product_id' => ['prod_hacker'], 'price_ids' => ['price_hacker'] },
             { 'name' => 'Startups', 'product_id' => ['prod_startups'], 'price_ids' => ['price_startups'] },
             { 'name' => 'Business', 'product_id' => ['prod_business'], 'price_ids' => ['price_business'] }
           ])
    allow(Internal::Accounts::CloudPlanActivationConversionService).to receive(:new).and_return(conversion_service)
  end

  it 'records a paid plan change with the previous plan from the event' do
    track(:startups, status: 'active', previous: { plan: prices[:hacker] })

    expect(Internal::Accounts::CloudPlanActivationConversionService).to have_received(:new).with(
      account: account, previous_plan_name: 'Hacker', current_plan_name: 'Startups', activated_at: Time.zone.at(1_763_000_000),
      conversion_value: 38.0, currency_code: 'USD'
    )
  end

  it 'records a converted trial as an activation from the free plan' do
    track(:business, status: 'active', previous: { status: 'past_due' }, trial_converted: true)

    expect(Internal::Accounts::CloudPlanActivationConversionService).to have_received(:new)
      .with(hash_including(previous_plan_name: 'Hacker', current_plan_name: 'Business', conversion_value: 78.0))
  end

  it 'records a converted trial from a late event that still says trialing' do
    track(:business, status: 'trialing', previous: { quantity: 1 }, trial_converted: true)

    expect(Internal::Accounts::CloudPlanActivationConversionService).to have_received(:new)
      .with(hash_including(previous_plan_name: 'Hacker', current_plan_name: 'Business'))
  end

  it 'does not record a plan picked during a trial' do
    track(:startups, status: 'trialing', previous: { plan: prices[:business] })

    expect(Internal::Accounts::CloudPlanActivationConversionService).not_to have_received(:new)
  end

  it 'does not record a paid subscription recovering from a failed payment' do
    track(:business, status: 'active', previous: { status: 'past_due' })

    expect(Internal::Accounts::CloudPlanActivationConversionService).not_to have_received(:new)
  end

  it 'does not record an update that changes neither plan nor trial' do
    track(:business, status: 'active', previous: { quantity: 1 })

    expect(Internal::Accounts::CloudPlanActivationConversionService).not_to have_received(:new)
  end
end
