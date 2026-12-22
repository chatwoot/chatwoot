require 'rails_helper'

describe Enterprise::Billing::CreateStripeCustomerService do
  subject(:create_stripe_customer_service) { described_class }

  let(:account) { create(:account) }
  let!(:admin1) { create(:user, account: account, role: :administrator) }
  let(:admin2) { create(:user, account: account, role: :administrator) }
  let(:subscriptions_list) { double }
  let(:current_period_end) { 1_686_567_520 }
  let(:subscription_ends_on) { Time.zone.at(current_period_end).as_json }
  let(:created_subscription) do
    {
      plan: { id: 'price_random_number', product: 'prod_random_number' },
      quantity: 2,
      status: 'active',
      current_period_end: current_period_end
    }.with_indifferent_access
  end

  describe '#perform' do
    before do
      create(
        :installation_config,
        { name: 'CHATWOOT_CLOUD_PLANS', value: [
          { 'name' => 'A Plan Name', 'product_id' => ['prod_hacker_random'], 'price_ids' => ['price_hacker_random'] }
        ] }
      )
    end

    it 'preserves unrelated custom attributes, clears is_creating_customer, and reconciles default-plan features' do
      account.update!(
        custom_attributes: {
          'is_creating_customer' => true,
          'onboarding_source' => 'billing_page',
          'subscription_status' => 'past_due',
          'subscription_ends_on' => 1.day.ago
        }
      )
      account.enable_features!(:help_center)

      customer = double
      allow(Stripe::Customer).to receive(:create).and_return(customer)
      allow(customer).to receive(:id).and_return('cus_random_number')
      allow(Stripe::Subscription).to receive(:create).and_return(created_subscription)

      create_stripe_customer_service.new(account: account).perform

      expect(account.reload.custom_attributes).to include(
        'stripe_customer_id' => customer.id,
        'stripe_price_id' => 'price_random_number',
        'stripe_product_id' => 'prod_random_number',
        'subscribed_quantity' => 2,
        'plan_name' => 'A Plan Name',
        'onboarding_source' => 'billing_page',
        'subscription_status' => 'active',
        'subscription_ends_on' => subscription_ends_on
      )
      expect(account.custom_attributes).not_to have_key('is_creating_customer')
      expect(account).not_to be_feature_enabled('help_center')
    end

    it 'does not call stripe methods if customer id is present' do
      account.update!(custom_attributes: { stripe_customer_id: 'cus_random_number' })
      allow(subscriptions_list).to receive(:data).and_return([])
      allow(Stripe::Customer).to receive(:create)
      stripe_customer = Stripe::Customer.construct_from(id: 'cus_random_number', tax: { automatic_tax: 'unrecognized_location' })
      allow(Stripe::Customer).to receive(:retrieve).with({ id: 'cus_random_number', expand: ['tax'] }).and_return(stripe_customer)
      allow(Stripe::Subscription).to receive(:list).and_return(subscriptions_list)
      allow(Stripe::Subscription).to receive(:create).and_return(created_subscription)

      create_stripe_customer_service.new(account: account).perform

      expect(Stripe::Customer).not_to have_received(:create)
      expect(Stripe::Subscription)
        .to have_received(:create)
        .with({ customer: 'cus_random_number', items: [{ price: 'price_hacker_random', quantity: 2 }] })

      expect(account.reload.custom_attributes).to eq(
        {
          stripe_customer_id: 'cus_random_number',
          stripe_price_id: 'price_random_number',
          stripe_product_id: 'prod_random_number',
          subscribed_quantity: 2,
          plan_name: 'A Plan Name',
          subscription_status: 'active',
          subscription_ends_on: subscription_ends_on,
          subscription_cancels_on: nil,
          trial_ends_at: nil,
          billing_currency: 'usd'
        }.with_indifferent_access
      )
    end

    it 'turns tax on for the free plan of a returning customer whose location Stripe recognizes' do
      account.update!(custom_attributes: { stripe_customer_id: 'cus_random_number' })
      allow(subscriptions_list).to receive(:data).and_return([])
      allow(Stripe::Subscription).to receive(:list).and_return(subscriptions_list)
      stripe_customer = Stripe::Customer.construct_from(id: 'cus_random_number', tax: { automatic_tax: 'not_collecting' })
      allow(Stripe::Customer).to receive(:retrieve).with({ id: 'cus_random_number', expand: ['tax'] }).and_return(stripe_customer)
      allow(Stripe::Subscription).to receive(:create).and_return(created_subscription)

      create_stripe_customer_service.new(account: account).perform

      expect(Stripe::Subscription).to have_received(:create).with(
        { customer: 'cus_random_number', items: [{ price: 'price_hacker_random', quantity: 2 }], automatic_tax: { enabled: true } }
      )
    end

    it 'calls stripe methods to create a customer and updates the account' do
      customer = double
      allow(Stripe::Customer).to receive(:create).and_return(customer)
      allow(customer).to receive(:id).and_return('cus_random_number')
      allow(Stripe::Subscription).to receive(:create).and_return(created_subscription)

      create_stripe_customer_service.new(account: account).perform

      expect(Stripe::Customer).to have_received(:create).with(
        { name: account.name, email: admin1.email }
      )
      expect(Stripe::Subscription)
        .to have_received(:create)
        .with({ customer: customer.id, items: [{ price: 'price_hacker_random', quantity: 2 }] })

      expect(account.reload.custom_attributes).to eq(
        {
          stripe_customer_id: customer.id,
          stripe_price_id: 'price_random_number',
          stripe_product_id: 'prod_random_number',
          subscribed_quantity: 2,
          plan_name: 'A Plan Name',
          subscription_status: 'active',
          subscription_ends_on: subscription_ends_on,
          subscription_cancels_on: nil,
          trial_ends_at: nil,
          billing_currency: 'usd'
        }.with_indifferent_access
      )
    end

    it 'sets the billing country override when the account currency requires it' do
      with_modified_env ENABLE_MULTI_CURRENCY_BILLING: 'true' do
        account.update!(custom_attributes: { billing_currency: 'brl' })
        customer = double
        allow(Stripe::Customer).to receive(:create).and_return(customer)
        allow(customer).to receive(:id).and_return('cus_random_number')
        allow(Stripe::Subscription).to receive(:create).and_return(created_subscription)

        create_stripe_customer_service.new(account: account).perform

        expect(Stripe::Customer).to have_received(:create).with(
          { name: account.name, email: admin1.email, address: { country: 'BR' }, preferred_locales: ['pt-BR'] }
        )
      end
    end
  end

  describe 'when checking for existing subscriptions' do
    before do
      create(
        :installation_config,
        { name: 'CHATWOOT_CLOUD_PLANS', value: [
          { 'name' => 'A Plan Name', 'product_id' => ['prod_hacker_random'], 'price_ids' => ['price_hacker_random'] }
        ] }
      )
    end

    context 'when account has no stripe_customer_id' do
      it 'creates a new subscription' do
        customer = double
        allow(Stripe::Customer).to receive(:create).and_return(customer)
        allow(customer).to receive(:id).and_return('cus_random_number')
        allow(Stripe::Subscription).to receive(:create).and_return(created_subscription)

        create_stripe_customer_service.new(account: account).perform

        expect(Stripe::Customer).to have_received(:create)
        expect(Stripe::Subscription).to have_received(:create)
      end
    end

    context 'when account has stripe_customer_id' do
      let(:stripe_customer_id) { 'cus_random_number' }

      before do
        account.update!(custom_attributes: { stripe_customer_id: stripe_customer_id })
      end

      context 'when customer has an active non-default subscription' do
        before do
          allow(Stripe::Subscription).to receive(:list).and_return(subscriptions_list)
          allow(subscriptions_list).to receive(:data).and_return([{ 'status' => 'active', 'plan' => { 'id' => 'price_paid_plan' } }])
          allow(Stripe::Subscription).to receive(:create)
        end

        it 'does not create a new subscription' do
          create_stripe_customer_service.new(account: account).perform

          expect(Stripe::Subscription).not_to have_received(:create)
          expect(Stripe::Subscription).to have_received(:list).with(customer: stripe_customer_id, limit: 100)
        end
      end
    end
  end

  describe 'when the first administrator claimed a trial' do
    let(:trial_end) { 15.days.from_now.to_i }
    let(:trial_subscription) do
      Stripe::Subscription.construct_from(
        id: 'sub_trial', status: 'trialing', quantity: 2, trial_end: trial_end, current_period_end: trial_end,
        cancel_at: nil, cancel_at_period_end: false,
        plan: { id: 'price_business', product: 'prod_business', currency: 'usd' }
      )
    end

    before do
      create(
        :installation_config,
        { name: 'CHATWOOT_CLOUD_PLANS', value: [
          { 'name' => 'Hacker', 'product_id' => ['prod_hacker'], 'price_ids' => ['price_hacker'] },
          { 'name' => 'Business', 'product_id' => ['prod_business'], 'price_ids' => ['price_business'] }
        ] }
      )
      account.update!(custom_attributes: { 'trial_pending' => true, 'is_creating_customer' => true })
      account.enable_features!('channel_email', 'captain_integration')
      allow(Stripe::Customer).to receive(:create).and_return(Stripe::Customer.construct_from(id: 'cus_trial'))
      allow(Stripe::Subscription).to receive(:create).and_return(trial_subscription)
    end

    it 'subscribes to the trial plan without a card and cancels it if none is added by the trial end' do
      freeze_time do
        create_stripe_customer_service.new(account: account).perform

        expect(Stripe::Subscription).to have_received(:create).with(
          customer: 'cus_trial',
          items: [{ price: 'price_business', quantity: 2 }],
          trial_end: 15.days.from_now.to_i,
          trial_settings: { end_behavior: { missing_payment_method: 'cancel' } }
        )
      end
    end

    it 'records the trial with no Captain credits until a card is added' do
      freeze_time do
        create_stripe_customer_service.new(account: account).perform

        expect(account.reload.custom_attributes).to include(
          'plan_name' => 'Business',
          'subscription_status' => 'trialing',
          'subscribed_quantity' => 2,
          'trial_started_at' => Time.current.as_json,
          'trial_ends_at' => Time.zone.at(trial_end).as_json,
          'card_on_file' => false
        )
        expect(account.custom_attributes).not_to have_key('trial_pending')
        expect(account.cloud_trial_state).to eq('no_card')
        expect(account.limits['captain_responses']).to eq(0)
      end
    end

    it 'gives the plan features except the ones that need a card' do
      create_stripe_customer_service.new(account: account).perform

      expect(account.reload.enabled_features.keys).to include('sla', 'help_center', 'campaigns')
      expect(account.enabled_features.keys).not_to include('channel_email', 'inbound_emails', 'captain_integration', 'custom_tools')
    end

    it 'keeps a deletion requested while setup waited on Stripe and cancels the trial it set up' do
      cancel_service = instance_double(Enterprise::Billing::CancelCloudSubscriptionsService, perform: nil)
      allow(Enterprise::Billing::CancelCloudSubscriptionsService).to receive(:new).and_return(cancel_service)
      allow(Stripe::Subscription).to receive(:create) do
        Account.find(account.id).mark_for_deletion
        trial_subscription
      end

      create_stripe_customer_service.new(account: account).perform

      expect(account.reload.custom_attributes).to include('marked_for_deletion_reason' => 'manual_deletion', 'stripe_customer_id' => 'cus_trial')
      expect(account.custom_attributes['marked_for_deletion_at']).to be_present
      expect(cancel_service).to have_received(:perform)
    end

    it 'does not cancel the trial of an account that is not being deleted' do
      allow(Enterprise::Billing::CancelCloudSubscriptionsService).to receive(:new)

      create_stripe_customer_service.new(account: account).perform

      expect(Enterprise::Billing::CancelCloudSubscriptionsService).not_to have_received(:new)
    end

    it 'applies the trial features on a retry after they failed to apply' do
      account.update!(custom_attributes: {
                        'stripe_customer_id' => 'cus_trial', 'plan_name' => 'Business', 'subscription_status' => 'trialing',
                        'trial_started_at' => Time.current, 'card_on_file' => false
                      })
      allow(Stripe::Subscription).to receive(:list).and_return(Stripe::ListObject.construct_from(data: [trial_subscription]))

      expect(create_stripe_customer_service.new(account: account).perform).to be(false)

      expect(Stripe::Subscription).not_to have_received(:create)
      expect(account.reload.enabled_features.keys).to include('sla')
      expect(account.enabled_features.keys).not_to include('channel_email', 'captain_integration')
    end
  end
end
