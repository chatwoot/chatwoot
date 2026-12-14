require 'rails_helper'

describe Enterprise::Billing::TrialService do
  subject(:service) { described_class.new(account: account) }

  let(:account) do
    create(:account,
           custom_attributes: {
             'stripe_customer_id' => 'cus_123', 'plan_name' => 'Business', 'subscription_status' => 'trialing',
             'trial_started_at' => 1.day.ago, 'card_on_file' => false
           },
           limits: { 'captain_responses' => 0 })
  end
  let(:customer_with_card) { Stripe::Customer.construct_from(id: 'cus_123', invoice_settings: { default_payment_method: 'pm_123' }) }
  let(:customer_without_card) { Stripe::Customer.construct_from(id: 'cus_123', invoice_settings: { default_payment_method: nil }) }

  before do
    create(:installation_config, name: 'CHATWOOT_CLOUD_PLANS', value: [
             { 'name' => 'Hacker', 'product_id' => ['prod_hacker'], 'price_ids' => ['price_hacker'] },
             { 'name' => 'Business', 'product_id' => ['prod_business'], 'price_ids' => ['price_business'] }
           ])
    Enterprise::Billing::ReconcilePlanFeaturesService.new(account: account).perform
  end

  describe '#sync_card' do
    it 'unlocks email and Captain and grants the trial credits once a card is added' do
      service.sync_card(customer_with_card)

      account.reload
      expect(account.cloud_trial_state).to eq('card')
      expect(account.custom_attributes['trial_captain_responses']).to eq(described_class::TRIAL_CAPTAIN_RESPONSES)
      expect(account.limits['captain_responses']).to eq(described_class::TRIAL_CAPTAIN_RESPONSES)
      expect(account).to be_feature_enabled('channel_email')
      expect(account).to be_feature_enabled('captain_integration')
    end

    it 'grants the trial credits only once when the card is removed and added again' do
      service.sync_card(customer_with_card)
      described_class.new(account: account.reload).sync_card(customer_without_card)
      described_class.new(account: account.reload).sync_card(customer_with_card)

      expect(account.reload.limits['captain_responses']).to eq(described_class::TRIAL_CAPTAIN_RESPONSES)
    end

    it 'locks email and Captain again when the card is removed during the trial' do
      service.sync_card(customer_with_card)
      described_class.new(account: account.reload).sync_card(customer_without_card)

      account.reload
      expect(account.cloud_trial_state).to eq('no_card')
      expect(account).not_to be_feature_enabled('channel_email')
      expect(account).not_to be_feature_enabled('captain_integration')
      expect(account).to be_feature_enabled('sla')
    end

    it 'counts a legacy default source as a card' do
      service.sync_card(Stripe::Customer.construct_from(id: 'cus_123', invoice_settings: {}, default_source: 'card_123'))

      expect(account.reload.cloud_trial_state).to eq('card')
    end
  end

  describe 'Account#cloud_trial_state' do
    it 'is ended once the trial is cancelled and the account is back on the free plan' do
      account.update!(custom_attributes: account.custom_attributes.merge('plan_name' => 'Hacker', 'subscription_status' => 'active'))

      expect(account.cloud_trial_state).to eq('ended')
    end

    it 'is blank for an account that never had a trial' do
      account.update!(custom_attributes: account.custom_attributes.except('trial_started_at'))

      expect(account.cloud_trial_state).to be_nil
    end
  end

  describe '.subscription_params' do
    let(:hacker_plan) do
      { 'name' => 'Hacker', 'product_id' => ['prod_hacker'], 'price_ids' => { 'usd' => ['price_hacker'], 'brl' => ['price_hacker_brl'] } }
    end

    before do
      InstallationConfig.find_by(name: 'CHATWOOT_CLOUD_PLANS').update!(value: [
                                                                         hacker_plan,
                                                                         { 'name' => 'Business', 'product_id' => ['prod_business'],
                                                                           'price_ids' => { 'usd' => ['price_business'] } }
                                                                       ])
      account.update!(custom_attributes: { 'billing_currency' => 'brl' })
      allow(GlobalConfigService).to receive(:load).and_call_original
      allow(GlobalConfigService).to receive(:load).with(Enterprise::Billing::Currencies::FEATURE_CONFIG, 'false').and_return('true')
    end

    it 'fails instead of billing the trial in another currency when the plan has no price in the chosen one' do
      expect { described_class.subscription_params(account) }.to raise_error do |error|
        expect(error.class.name).to eq('Enterprise::Billing::PlanConfiguration::UnknownPlan')
      end
    end

    it 'uses the price in the chosen currency' do
      InstallationConfig.find_by(name: 'CHATWOOT_CLOUD_PLANS').update!(value: [
                                                                         { 'name' => 'Business', 'product_id' => ['prod_business'],
                                                                           'price_ids' => { 'usd' => ['price_business'],
                                                                                            'brl' => ['price_business_brl'] } }
                                                                       ])

      expect(described_class.subscription_params(account)[:items]).to eq([{ price: 'price_business_brl', quantity: 2 }])
    end
  end

  describe '.enabled?' do
    it 'is off outside Chatwoot Cloud even when the config is on' do
      allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(false)
      allow(GlobalConfigService).to receive(:load).with(described_class::ENABLED_CONFIG, 'false').and_return(true)

      expect(described_class.enabled?).to be(false)
    end

    it 'follows the config on Chatwoot Cloud' do
      allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
      allow(GlobalConfigService).to receive(:load).with(described_class::ENABLED_CONFIG, 'false').and_return(true)

      expect(described_class.enabled?).to be(true)
    end
  end
end
