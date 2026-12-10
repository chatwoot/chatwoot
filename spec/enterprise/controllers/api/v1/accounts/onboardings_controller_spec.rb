require 'rails_helper'

RSpec.describe 'Enterprise Onboarding API', type: :request do
  let(:account) { create(:account, domain: 'example.com') }
  let(:admin) { create(:user, account: account, role: :administrator) }

  describe 'PATCH /api/v1/accounts/{account.id}/onboarding' do
    context 'when finalizing account_details' do
      # Inbox/help-center setup is a cloud-only step; off cloud the flow finishes at account_details.
      before do
        account.update!(custom_attributes: { 'onboarding_step' => 'account_details' })
        allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
      end

      it 'invokes HelpCenterCreationService when website is present' do
        service = instance_double(Onboarding::HelpCenterCreationService, perform: nil)
        allow(Onboarding::HelpCenterCreationService).to receive(:new).and_return(service)

        patch "/api/v1/accounts/#{account.id}/onboarding",
              params: { website: 'acme.com', onboarding_step: 'account_details' },
              headers: admin.create_new_auth_token, as: :json

        expect(Onboarding::HelpCenterCreationService).to have_received(:new) do |arg_account, arg_user|
          expect(arg_account.id).to eq(account.id)
          expect(arg_user.id).to eq(admin.id)
        end
        expect(service).to have_received(:perform)
      end
    end

    context 'when the admin picks a billing currency' do
      let(:params) { { website: 'acme.com', locale: 'pt_BR', onboarding_step: 'account_details' } }

      before do
        account.update!(custom_attributes: { 'onboarding_step' => 'account_details' })
        allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
        allow(Enterprise::Billing::Currencies).to receive(:enabled?).and_return(true)
        allow(Enterprise::Billing::TrialService).to receive(:enabled?).and_return(true)
        allow(Enterprise::CreateStripeCustomerJob).to receive(:perform_later)
        allow(Onboarding::HelpCenterCreationService).to receive(:new).and_return(instance_double(Onboarding::HelpCenterCreationService, perform: nil))
      end

      it 'stores the picked currency without starting the trial yet' do
        patch "/api/v1/accounts/#{account.id}/onboarding",
              params: params.merge(billing_currency: 'usd'), headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(account.reload.custom_attributes['billing_currency']).to eq('usd')
        expect(account.billing_currency).to eq('usd')
        expect(account.billing_currency_selection_required?).to be(false)
        expect(account.custom_attributes).not_to have_key('trial_pending')
        expect(Enterprise::CreateStripeCustomerJob).not_to have_received(:perform_later)
      end

      it 'keeps suggesting the currency from the locale when none is sent' do
        patch "/api/v1/accounts/#{account.id}/onboarding", params: params, headers: admin.create_new_auth_token, as: :json

        expect(account.reload.custom_attributes).not_to have_key('billing_currency')
        expect(account.billing_currency).to eq('brl')
      end

      it 'rejects an unsupported currency' do
        patch "/api/v1/accounts/#{account.id}/onboarding",
              params: params.merge(billing_currency: 'eur'), headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(account.reload.custom_attributes['onboarding_step']).to eq('account_details')
        expect(account.custom_attributes).not_to have_key('billing_currency')
      end

      it 'does not change the currency when the step is replayed' do
        patch "/api/v1/accounts/#{account.id}/onboarding",
              params: params.merge(billing_currency: 'brl'), headers: admin.create_new_auth_token, as: :json
        patch "/api/v1/accounts/#{account.id}/onboarding",
              params: params.merge(billing_currency: 'usd'), headers: admin.create_new_auth_token, as: :json

        expect(account.reload.custom_attributes['billing_currency']).to eq('brl')
      end

      it 'ignores the currency for a Shopify-billed account' do
        shopify_account = create(
          :account,
          internal_attributes: { 'billing_provider' => 'shopify', 'signup_source' => 'shopify' },
          custom_attributes: { 'onboarding_step' => 'account_details', 'billing_currency' => 'usd' }
        )
        shopify_admin = create(:user, account: shopify_account, role: :administrator)

        patch "/api/v1/accounts/#{shopify_account.id}/onboarding",
              params: params.merge(billing_currency: 'brl'), headers: shopify_admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(shopify_account.reload.custom_attributes['billing_currency']).to eq('usd')
      end

      it 'ignores the currency when multi-currency billing is off' do
        allow(Enterprise::Billing::Currencies).to receive(:enabled?).and_return(false)

        patch "/api/v1/accounts/#{account.id}/onboarding",
              params: params.merge(billing_currency: 'brl'), headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(account.reload.custom_attributes).not_to have_key('billing_currency')
      end
    end

    context 'when the admin finishes onboarding' do
      before do
        account.update!(custom_attributes: { 'onboarding_step' => 'inbox_setup', 'billing_currency' => 'usd' })
        allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
        allow(Enterprise::Billing::TrialService).to receive(:enabled?).and_return(true)
        allow(Enterprise::CreateStripeCustomerJob).to receive(:perform_later)
      end

      it 'starts the trial' do
        patch "/api/v1/accounts/#{account.id}/onboarding",
              params: { onboarding_step: 'inbox_setup' }, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(account.reload.custom_attributes).not_to have_key('onboarding_step')
        expect(account.custom_attributes['trial_pending']).to be(true)
        expect(Enterprise::CreateStripeCustomerJob).to have_received(:perform_later).with(account).once
      end

      it 'does not start the trial again when the step is replayed' do
        2.times do
          patch "/api/v1/accounts/#{account.id}/onboarding",
                params: { onboarding_step: 'inbox_setup' }, headers: admin.create_new_auth_token, as: :json
        end

        expect(Enterprise::CreateStripeCustomerJob).to have_received(:perform_later).once
      end
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/onboarding/help_center_generation' do
    context 'when help center generation is in progress' do
      let(:generation_id) { 'generation-123' }
      let!(:portal) { create(:portal, account_id: account.id) }
      let!(:category) { create(:category, portal: portal, account_id: account.id) }

      before do
        account.update!(custom_attributes: { 'help_center_generation_id' => generation_id })
        create(:article, portal: portal, category: category, account_id: account.id, author_id: admin.id)
        Onboarding::HelpCenterGenerationState.start(generation_id, total: 3)
        Onboarding::HelpCenterGenerationState.record_article_finished(generation_id)
      end

      after do
        Redis::Alfred.delete(Onboarding::HelpCenterGenerationState.key(generation_id))
      end

      it 'returns Redis state and help center counts' do
        get "/api/v1/accounts/#{account.id}/onboarding/help_center_generation",
            headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body).to include(
          'generation_id' => generation_id,
          'articles_count' => 1,
          'categories_count' => 1
        )
        expect(response.parsed_body['state']).to include(
          'status' => 'generating',
          'finished' => '1',
          'total' => '3'
        )
      end
    end
  end
end
