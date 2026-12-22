require 'rails_helper'

describe Enterprise::Billing::HandleStripeEventService do
  let(:trial_end) { 1_790_845_600 }
  let(:next_period_end) { 1_793_437_600 }
  let(:prices) do
    {
      hacker: { id: 'price_hacker', product: 'prod_hacker', amount: 0, currency: 'usd' },
      startups: { id: 'price_startups', product: 'prod_startups', amount: 1900, currency: 'usd' },
      business: { id: 'price_business', product: 'prod_business', amount: 3900, currency: 'usd' }
    }
  end
  let!(:account) do
    create(:account,
           custom_attributes: {
             'stripe_customer_id' => 'cus_123', 'plan_name' => 'Business', 'subscription_status' => 'trialing',
             'subscription_ends_on' => Time.zone.at(trial_end), 'trial_started_at' => 2.days.ago, 'card_on_file' => true,
             'trial_captain_responses' => 300, 'captain_responses_usage' => 120
           },
           limits: { 'captain_responses' => 300 })
  end
  let(:conversion_service) { instance_double(Internal::Accounts::CloudPlanActivationConversionService, perform: nil) }

  def subscription_on(plan, status:, period_end:)
    {
      id: 'sub_123', object: 'subscription', customer: 'cus_123', status: status, quantity: 5, trial_end: trial_end,
      current_period_end: period_end, cancel_at: nil, cancel_at_period_end: false, plan: prices.fetch(plan)
    }
  end

  def deliver_subscription_update(plan, status:, period_end:, previous:)
    subscription = subscription_on(plan, status: status, period_end: period_end)
    allow(Stripe::Subscription).to receive(:retrieve)
      .with('sub_123', { stripe_version: '2024-06-20' })
      .and_return(Stripe::Subscription.construct_from(subscription))
    event = Stripe::Event.construct_from(
      type: 'customer.subscription.updated', api_version: '2024-06-20', created: account.created_at.to_i + 15.days.to_i,
      data: { object: subscription, previous_attributes: previous }
    )
    described_class.new.perform(event: event)
  end

  before do
    allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
    create(:installation_config, name: 'CHATWOOT_CLOUD_PLANS', value: [
             { 'name' => 'Hacker', 'product_id' => ['prod_hacker'], 'price_ids' => ['price_hacker'] },
             { 'name' => 'Startups', 'product_id' => ['prod_startups'], 'price_ids' => ['price_startups'] },
             { 'name' => 'Business', 'product_id' => ['prod_business'], 'price_ids' => ['price_business'] }
           ])
    create(:installation_config, name: 'CAPTAIN_CLOUD_PLAN_LIMITS', value: {
             'hacker' => { 'responses' => 0 }, 'startups' => { 'responses' => 1000 }, 'business' => { 'responses' => 3000 }
           })
    allow(Internal::Accounts::CloudPlanActivationConversionService).to receive(:new).and_return(conversion_service)
  end

  describe 'when Stripe says the trial will end' do
    def deliver_trial_will_end(current_status:)
      allow(Stripe::Subscription).to receive(:retrieve)
        .with('sub_123', { stripe_version: '2024-06-20' })
        .and_return(Stripe::Subscription.construct_from(subscription_on(:business, status: current_status, period_end: trial_end)))
      event = Stripe::Event.construct_from(
        type: 'customer.subscription.trial_will_end', api_version: '2024-06-20', created: account.created_at.to_i + 12.days.to_i,
        data: { object: subscription_on(:business, status: 'trialing', period_end: trial_end) }
      )
      described_class.new.perform(event: event)
    end

    it 'sends one reminder for the trial end, even when the event is delivered again' do
      expect do
        deliver_trial_will_end(current_status: 'trialing')
        deliver_trial_will_end(current_status: 'trialing')
      end.to have_enqueued_mail(AdministratorNotifications::AccountNotificationMailer, :trial_ending).once
    end

    it 'sends no reminder when the trial was already ended' do
      expect { deliver_trial_will_end(current_status: 'past_due') }
        .not_to have_enqueued_mail(AdministratorNotifications::AccountNotificationMailer, :trial_ending)
    end
  end

  describe 'when the trial converts to a paid subscription' do
    it 'replaces the trial credits with the plan allowance and clears the trial' do
      deliver_subscription_update(:business, status: 'active', period_end: next_period_end, previous: { status: 'trialing' })

      account.reload
      expect(account.limits['captain_responses']).to eq(3000)
      expect(account.custom_attributes['captain_responses_usage']).to eq(0)
      expect(account.custom_attributes).not_to have_key('trial_started_at')
      expect(account.custom_attributes['trial_ends_at']).to be_nil
      expect(account.cloud_trial_state).to be_nil
      expect(account).to be_feature_enabled('channel_email')
    end

    it 'tracks the conversion as an activation from the free plan' do
      deliver_subscription_update(:business, status: 'active', period_end: next_period_end, previous: { status: 'trialing' })

      expect(Internal::Accounts::CloudPlanActivationConversionService).to have_received(:new).with(
        hash_including(previous_plan_name: 'Hacker', current_plan_name: 'Business', conversion_value: 195.0, currency_code: 'USD')
      )
    end
  end

  describe 'when a trial that ended on the free plan is later billed' do
    before do
      account.update!(custom_attributes: account.custom_attributes.merge('plan_name' => 'Hacker', 'subscription_status' => 'active',
                                                                         'captain_responses_usage' => 0),
                      limits: { 'captain_responses' => 0 })
    end

    it 'grants the full plan allowance on a paid upgrade' do
      deliver_subscription_update(:business, status: 'active', period_end: next_period_end, previous: { plan: prices[:hacker] })

      expect(account.reload.limits['captain_responses']).to eq(3000)
    end

    it 'renews the free plan like any other account' do
      account.update!(custom_attributes: account.custom_attributes.merge('captain_responses_usage' => 40))
      deliver_subscription_update(:hacker, status: 'active', period_end: next_period_end, previous: { current_period_end: trial_end })

      account.reload
      expect(account.limits['captain_responses']).to eq(0)
      expect(account.custom_attributes['captain_responses_usage']).to eq(0)
    end
  end

  describe 'when the first payment after the trial fails and is paid later' do
    it 'keeps the trial credits until the payment succeeds, then grants the plan allowance' do
      deliver_subscription_update(:business, status: 'past_due', period_end: next_period_end, previous: { status: 'trialing' })

      account.reload
      expect(account.limits['captain_responses']).to eq(300)
      expect(account.custom_attributes['captain_responses_usage']).to eq(120)

      deliver_subscription_update(:business, status: 'active', period_end: next_period_end, previous: { status: 'past_due' })

      account.reload
      expect(account.limits['captain_responses']).to eq(3000)
      expect(account.custom_attributes['captain_responses_usage']).to eq(0)
    end

    it 'tracks the conversion once the payment succeeds' do
      deliver_subscription_update(:business, status: 'past_due', period_end: next_period_end, previous: { status: 'trialing' })

      expect(account.reload.custom_attributes).to have_key('trial_started_at')
      expect(Internal::Accounts::CloudPlanActivationConversionService).not_to have_received(:new)

      deliver_subscription_update(:business, status: 'active', period_end: next_period_end, previous: { status: 'past_due' })

      expect(account.reload.custom_attributes).not_to have_key('trial_started_at')
      expect(Internal::Accounts::CloudPlanActivationConversionService).to have_received(:new)
        .with(hash_including(previous_plan_name: 'Hacker', current_plan_name: 'Business', conversion_value: 195.0)).once
    end
  end

  describe 'when a trial event arrives after the subscription turned active' do
    let(:trial_end) { 13.days.from_now.to_i }

    it 'tracks the conversion from the subscription as it is now' do
      allow(Stripe::Subscription).to receive(:retrieve)
        .with('sub_123', { stripe_version: '2024-06-20' })
        .and_return(Stripe::Subscription.construct_from(subscription_on(:business, status: 'active', period_end: next_period_end)))
      trial_seats = subscription_on(:startups, status: 'trialing', period_end: trial_end).merge(quantity: 2)
      late_event = Stripe::Event.construct_from(
        type: 'customer.subscription.updated', api_version: '2024-06-20', created: account.created_at.to_i + 2.days.to_i,
        data: { object: trial_seats, previous_attributes: { quantity: 1 } }
      )

      described_class.new.perform(event: late_event)

      expect(account.reload.custom_attributes).not_to have_key('trial_started_at')
      expect(Internal::Accounts::CloudPlanActivationConversionService).to have_received(:new).with(
        account: account, previous_plan_name: 'Hacker', current_plan_name: 'Business', activated_at: Time.zone.at(trial_end),
        conversion_value: 195.0, currency_code: 'USD'
      ).once
    end
  end

  describe 'when tracking the conversion fails' do
    it 'keeps the trial so that Stripe\'s retry still tracks the conversion' do
      attempts = 0
      allow(conversion_service).to receive(:perform) do
        attempts += 1
        raise ActiveRecord::ConnectionTimeoutError if attempts == 1
      end

      expect do
        deliver_subscription_update(:business, status: 'active', period_end: next_period_end, previous: { status: 'trialing' })
      end.to raise_error(ActiveRecord::ConnectionTimeoutError)
      expect(account.reload.custom_attributes).to have_key('trial_started_at')

      deliver_subscription_update(:business, status: 'active', period_end: next_period_end, previous: { status: 'trialing' })

      expect(account.reload.custom_attributes).not_to have_key('trial_started_at')
      expect(conversion_service).to have_received(:perform).twice
    end
  end

  describe 'when the plan changes during the trial' do
    it 'keeps the trial credits and does not track an activation' do
      deliver_subscription_update(:startups, status: 'trialing', period_end: trial_end, previous: { plan: prices[:business] })

      account.reload
      expect(account.custom_attributes).to include('plan_name' => 'Startups', 'trial_ends_at' => Time.zone.at(trial_end).as_json)
      expect(account.limits['captain_responses']).to eq(300)
      expect(account.cloud_trial_state).to eq('card')
      expect(Internal::Accounts::CloudPlanActivationConversionService).not_to have_received(:new)
    end

    it 'keeps the card-required features locked when there is no card' do
      account.update!(custom_attributes: account.custom_attributes.merge('card_on_file' => false))

      deliver_subscription_update(:startups, status: 'trialing', period_end: trial_end, previous: { plan: prices[:business] })

      expect(account.reload).not_to be_feature_enabled('channel_email')
      expect(account).to be_feature_enabled('help_center')
    end
  end

  describe 'when Stripe cancels a trial that ended without a card' do
    it 'moves the account to the free plan as an ended trial with no credits' do
      account.update!(custom_attributes: account.custom_attributes.merge('card_on_file' => false, 'trial_captain_responses' => nil),
                      limits: { 'captain_responses' => 0 })
      allow(Stripe::Subscription).to receive(:list).and_return(Struct.new(:data).new([]))
      free_subscription = subscription_on(:hacker, status: 'active', period_end: next_period_end).merge(id: 'sub_free', trial_end: nil)
      allow(Stripe::Subscription).to receive(:create).and_return(Stripe::Subscription.construct_from(free_subscription))
      unlocated_customer = Stripe::Customer.construct_from(id: 'cus_123', tax: { automatic_tax: 'unrecognized_location' })
      allow(Stripe::Customer).to receive(:retrieve).and_return(unlocated_customer)
      cancelled = subscription_on(:business, status: 'canceled', period_end: trial_end)
      event = Stripe::Event.construct_from(type: 'customer.subscription.deleted', api_version: '2024-06-20', data: { object: cancelled })

      described_class.new.perform(event: event)

      account.reload
      expect(account.custom_attributes).to include('plan_name' => 'Hacker', 'subscription_status' => 'active', 'trial_ends_at' => nil)
      expect(account.cloud_trial_state).to eq('ended')
      expect(account.limits['captain_responses']).to eq(0)
      expect(account).not_to be_feature_enabled('sla')
      expect(Stripe::Subscription).to have_received(:create).with(customer: 'cus_123', items: [{ price: 'price_hacker', quantity: 2 }])
    end
  end

  describe 'customer updates' do
    let(:customer_event) do
      Stripe::Event.construct_from(type: 'customer.updated', api_version: '2024-06-20', data: { object: { id: 'cus_123', object: 'customer' } })
    end

    it 'syncs the card of a trialing account from the customer as it is now' do
      account.update!(custom_attributes: account.custom_attributes.merge('card_on_file' => false))
      allow(Stripe::Customer).to receive(:retrieve).with({ id: 'cus_123', expand: ['tax'] }).and_return(
        Stripe::Customer.construct_from(id: 'cus_123', invoice_settings: { default_payment_method: 'pm_123' })
      )

      described_class.new.perform(event: customer_event)

      expect(account.reload.cloud_trial_state).to eq('card')
      expect(account).to be_feature_enabled('captain_integration')
    end

    it 'leaves the card of an account that never had a trial alone' do
      account.update!(custom_attributes: account.custom_attributes.except('trial_started_at').merge('card_on_file' => false))
      allow(Stripe::Customer).to receive(:retrieve).and_return(
        Stripe::Customer.construct_from(id: 'cus_123', invoice_settings: { default_payment_method: 'pm_123' })
      )

      described_class.new.perform(event: customer_event)

      expect(account.reload.custom_attributes['card_on_file']).to be(false)
    end

    it 'turns tax on for the current subscriptions once Stripe can place the customer' do
      allow(Stripe::Customer).to receive(:retrieve).and_return(
        Stripe::Customer.construct_from(id: 'cus_123', tax: { automatic_tax: 'not_collecting' })
      )
      allow(Stripe::Subscription).to receive(:list).with(customer: 'cus_123', limit: 100).and_return(
        Stripe::ListObject.construct_from(data: [
                                            { id: 'sub_123', object: 'subscription', status: 'trialing', automatic_tax: { enabled: false } },
                                            { id: 'sub_456', object: 'subscription', status: 'active', automatic_tax: { enabled: true } }
                                          ])
      )
      allow(Stripe::Subscription).to receive(:update)

      described_class.new.perform(event: customer_event)

      expect(Stripe::Subscription).to have_received(:update).once
      expect(Stripe::Subscription).to have_received(:update).with('sub_123', automatic_tax: { enabled: true })
    end
  end
end
