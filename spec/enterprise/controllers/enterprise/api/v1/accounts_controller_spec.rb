require 'rails_helper'

RSpec.describe 'Enterprise Billing APIs', type: :request do
  let(:account) { create(:account) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let!(:agent) { create(:user, account: account, role: :agent) }

  describe 'GET /api/v1/accounts/{account.id}' do
    it 'exposes Stripe as the default billing provider' do
      get "/api/v1/accounts/#{account.id}",
          headers: admin.create_new_auth_token,
          as: :json

      expect(response.parsed_body['billing_provider']).to eq('stripe')
    end

    it 'exposes the Shopify billing provider' do
      shopify_account = create(:account, internal_attributes: { 'billing_provider' => 'shopify', 'signup_source' => 'shopify' })
      shopify_admin = create(:user, account: shopify_account, role: :administrator)

      get "/api/v1/accounts/#{shopify_account.id}",
          headers: shopify_admin.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['billing_provider']).to eq('shopify')
    end
  end

  describe 'API token access' do
    before do
      allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
      account.disable_features!('api_and_webhooks')
    end

    it 'returns forbidden when API and webhook access is disabled for the account' do
      get "/enterprise/api/v1/accounts/#{account.id}/limits",
          headers: { api_access_token: admin.access_token.token },
          as: :json

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body['error']).to eq('API access is not enabled for this account')
    end

    it 'allows session-authenticated requests' do
      get "/enterprise/api/v1/accounts/#{account.id}/limits",
          headers: admin.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'API token access when the account enforces MFA' do
    before do
      skip('Skipping since MFA is not configured in this environment') unless Chatwoot.encryption_configured?
      allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
      account.enable_features!('api_and_webhooks')
      account.update!(enforce_mfa: true)
    end

    it 'blocks api_access_token requests from non-enrolled users' do
      get "/enterprise/api/v1/accounts/#{account.id}/limits",
          headers: { api_access_token: admin.access_token.token },
          as: :json

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body['error_code']).to eq('mfa_enrollment_required')
    end

    it 'allows enrolled users' do
      admin.enable_two_factor!
      admin.update!(otp_required_for_login: true)

      get "/enterprise/api/v1/accounts/#{account.id}/limits",
          headers: { api_access_token: admin.access_token.token },
          as: :json

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'POST /enterprise/api/v1/accounts/{account.id}/subscription' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/enterprise/api/v1/accounts/#{account.id}/subscription", as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      context 'when it is an agent' do
        it 'returns unauthorized' do
          post "/enterprise/api/v1/accounts/#{account.id}/subscription",
               headers: agent.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:unauthorized)
        end
      end

      context 'when it is an admin' do
        it 'enqueues a job' do
          expect do
            post "/enterprise/api/v1/accounts/#{account.id}/subscription",
                 headers: admin.create_new_auth_token,
                 as: :json
          end.to have_enqueued_job(Enterprise::CreateStripeCustomerJob).with(account)
          expect(account.reload.custom_attributes).to eq({ 'is_creating_customer': true }.with_indifferent_access)
        end

        it 'does not enqueue a job if a job is already enqueued' do
          account.update!(custom_attributes: { is_creating_customer: true })

          expect do
            post "/enterprise/api/v1/accounts/#{account.id}/subscription",
                 headers: admin.create_new_auth_token,
                 as: :json
          end.not_to have_enqueued_job(Enterprise::CreateStripeCustomerJob).with(account)
        end

        it 'does not enqueues a job if customer id is present' do
          account.update!(custom_attributes: { 'stripe_customer_id': 'cus_random_string' })

          expect do
            post "/enterprise/api/v1/accounts/#{account.id}/subscription",
                 headers: admin.create_new_auth_token,
                 as: :json
          end.not_to have_enqueued_job(Enterprise::CreateStripeCustomerJob).with(account)
        end

        it 'rejects Stripe setup for a Shopify account before creating customer state' do
          shopify_account = create(
            :account,
            internal_attributes: {
              'billing_provider' => 'shopify',
              'signup_source' => 'shopify'
            }
          )
          shopify_admin = create(:user, account: shopify_account, role: :administrator)
          shopify_account.enable_features!('shopify_integration')
          create(:installation_config, name: 'ENABLE_SHOPIFY_INTEGRATION', value: true)

          expect do
            post "/enterprise/api/v1/accounts/#{shopify_account.id}/subscription",
                 headers: shopify_admin.create_new_auth_token,
                 as: :json
          end.not_to have_enqueued_job(Enterprise::CreateStripeCustomerJob)

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body['error']).to eq(
            'This billing action is not available for Shopify-billed accounts'
          )
          expect(shopify_account.reload.custom_attributes).not_to have_key('is_creating_customer')
        end

        it 'rejects Stripe checkout for a Shopify account with residual customer metadata' do
          shopify_account = create(
            :account,
            internal_attributes: {
              'billing_provider' => 'shopify',
              'signup_source' => 'shopify'
            },
            custom_attributes: { 'stripe_customer_id' => 'cus_from_previous_billing' }
          )
          shopify_admin = create(:user, account: shopify_account, role: :administrator)
          shopify_account.enable_features!('shopify_integration')
          create(:installation_config, name: 'ENABLE_SHOPIFY_INTEGRATION', value: true)

          expect(Enterprise::Billing::CreateSessionService).not_to receive(:new)

          post "/enterprise/api/v1/accounts/#{shopify_account.id}/checkout",
               headers: shopify_admin.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:unprocessable_entity)
        end
      end
    end
  end

  describe 'POST /enterprise/api/v1/accounts/{account.id}/select_billing_currency' do
    let(:account) { create(:account, locale: 'pt_BR') }

    before { allow(Enterprise::Billing::Currencies).to receive(:enabled?).and_return(true) }

    [nil, '', '  ', 'eur'].each do |currency|
      it "rejects #{currency.inspect} without creating the Stripe customer" do
        expect do
          post "/enterprise/api/v1/accounts/#{account.id}/select_billing_currency",
               headers: admin.create_new_auth_token, params: { currency: currency }, as: :json
        end.not_to have_enqueued_job(Enterprise::CreateStripeCustomerJob)

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    it 'sets up billing with the trial that was waiting for the currency' do
      account.update!(custom_attributes: { 'trial_pending' => true })

      expect do
        post "/enterprise/api/v1/accounts/#{account.id}/select_billing_currency",
             headers: admin.create_new_auth_token, params: { currency: 'usd' }, as: :json
      end.to have_enqueued_job(Enterprise::CreateStripeCustomerJob).with(account)

      expect(account.reload.custom_attributes).to include('billing_currency' => 'usd', 'trial_pending' => true, 'is_creating_customer' => true)
    end
  end

  describe 'POST /enterprise/api/v1/accounts/{account.id}/checkout' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/enterprise/api/v1/accounts/#{account.id}/checkout", as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      context 'when it is an agent' do
        it 'returns unauthorized' do
          post "/enterprise/api/v1/accounts/#{account.id}/checkout",
               headers: agent.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:unauthorized)
        end
      end

      context 'when it is an admin and the stripe customer id is not present' do
        it 'returns error' do
          post "/enterprise/api/v1/accounts/#{account.id}/checkout",
               headers: admin.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:unprocessable_entity)
          json_response = JSON.parse(response.body)
          expect(json_response['error']).to eq('Please subscribe to a plan before viewing the billing details')
        end
      end

      context 'when it is an admin and the stripe customer is present' do
        it 'calls create session' do
          account.update!(custom_attributes: { 'stripe_customer_id': 'cus_random_string' })

          create_session_service = double
          allow(Enterprise::Billing::CreateSessionService).to receive(:new).and_return(create_session_service)
          allow(create_session_service).to receive(:create_session).and_return(create_session_service)
          allow(create_session_service).to receive(:url).and_return('https://billing.stripe.com/random_string')

          post "/enterprise/api/v1/accounts/#{account.id}/checkout",
               headers: admin.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:success)
          json_response = JSON.parse(response.body)
          expect(json_response['redirect_url']).to eq('https://billing.stripe.com/random_string')
        end
      end
    end
  end

  describe 'GET /enterprise/api/v1/accounts/{account.id}/limits' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/enterprise/api/v1/accounts/#{account.id}/limits", as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      before do
        InstallationConfig.where(name: 'DEPLOYMENT_ENV').first_or_create(value: 'cloud')
        InstallationConfig.where(name: 'CHATWOOT_CLOUD_PLANS').first_or_create(value: [{ 'name': 'Hacker' }])
      end

      context 'when it is an agent' do
        it 'returns unauthorized' do
          get "/enterprise/api/v1/accounts/#{account.id}/limits",
              headers: agent.create_new_auth_token,
              as: :json

          expect(response).to have_http_status(:success)
          json_response = JSON.parse(response.body)
          expect(json_response['id']).to eq(account.id)
          expect(json_response['limits']).to eq(
            {
              'conversation' => {
                'allowed' => 500,
                'consumed' => 0
              },
              'non_web_inboxes' => {
                'allowed' => 0,
                'consumed' => 0
              },
              'agents' => {
                'allowed' => 2,
                'consumed' => 2
              }
            }
          )
        end
      end

      context 'when it is an admin' do
        before do
          create(:conversation, account: account)
          create(:channel_api, account: account)
          InstallationConfig.where(name: 'DEPLOYMENT_ENV').first_or_create(value: 'cloud')
          InstallationConfig.where(name: 'CHATWOOT_CLOUD_PLANS').first_or_create(value: [{ 'name': 'Hacker' }])
        end

        it 'returns the limits if the plan is default' do
          account.update!(custom_attributes: { plan_name: 'Hacker' })
          get "/enterprise/api/v1/accounts/#{account.id}/limits",
              headers: admin.create_new_auth_token,
              as: :json

          expected_response = {
            'id' => account.id,
            'limits' => {
              'conversation' => {
                'allowed' => 500,
                'consumed' => 1
              },
              'non_web_inboxes' => {
                'allowed' => 0,
                'consumed' => 1
              },
              'agents' => {
                'allowed' => 2,
                'consumed' => 2
              }
            }
          }

          expect(response).to have_http_status(:ok)
          expect(JSON.parse(response.body)).to eq(expected_response)
        end

        it 'returns nil if the plan is not default' do
          account.update!(custom_attributes: { plan_name: 'Startups' })
          get "/enterprise/api/v1/accounts/#{account.id}/limits",
              headers: admin.create_new_auth_token,
              as: :json

          expected_response = {
            'id' => account.id,
            'limits' => {
              'agents' => {
                'allowed' => account.usage_limits[:agents],
                'consumed' => account.users.count
              },
              'conversation' => {},
              'captain' => {
                'documents' => { 'consumed' => 0, 'current_available' => ChatwootApp.max_limit, 'total_count' => ChatwootApp.max_limit },
                'responses' => { 'consumed' => 0, 'current_available' => ChatwootApp.max_limit, 'total_count' => ChatwootApp.max_limit }
              },
              'non_web_inboxes' => {}
            }
          }

          expect(response).to have_http_status(:ok)
          expect(JSON.parse(response.body)).to eq(expected_response)
        end

        it 'returns limits if a plan is not configured' do
          get "/enterprise/api/v1/accounts/#{account.id}/limits",
              headers: admin.create_new_auth_token,
              as: :json

          expected_response = {
            'id' => account.id,
            'limits' => {
              'conversation' => {
                'allowed' => 500,
                'consumed' => 1
              },
              'non_web_inboxes' => {
                'allowed' => 0,
                'consumed' => 1
              },
              'agents' => {
                'allowed' => 2,
                'consumed' => 2
              }
            }
          }
          expect(response).to have_http_status(:ok)
          expect(JSON.parse(response.body)).to eq(expected_response)
        end
      end

      context 'when the account is billed through Shopify' do
        let(:account) do
          create(
            :account,
            internal_attributes: { 'billing_provider' => 'shopify' },
            custom_attributes: { 'plan_name' => nil }
          )
        end

        it 'uses the Shopify catalog when resolving the provider default plan' do
          create(
            :installation_config,
            name: 'CHATWOOT_SHOPIFY_PLANS',
            value: [
              {
                'name' => 'Shopify Basic',
                'handle' => 'shopify-basic',
                'features' => [],
                'limits' => { 'agents' => 5, 'inboxes' => 10 }
              }
            ],
            locked: true
          )

          get "/enterprise/api/v1/accounts/#{account.id}/limits",
              headers: admin.create_new_auth_token,
              as: :json

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body.dig('limits', 'agents', 'allowed')).to eq(0)
        end
      end
    end
  end

  describe 'POST /enterprise/api/v1/accounts/{account.id}/topup_checkout' do
    let(:stripe_customer_id) { 'cus_test123' }
    let(:stripe_customer) do
      Stripe::Customer.construct_from(id: stripe_customer_id, invoice_settings: { default_payment_method: 'pm_test123' }, default_source: nil)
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
    end

    it 'returns unauthorized for unauthenticated user' do
      post "/enterprise/api/v1/accounts/#{account.id}/topup_checkout", as: :json
      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns unauthorized for agent' do
      post "/enterprise/api/v1/accounts/#{account.id}/topup_checkout",
           headers: agent.create_new_auth_token,
           params: { credits: 1000 },
           as: :json
      expect(response).to have_http_status(:unauthorized)
    end

    context 'when it is an admin' do
      before do
        account.update!(
          custom_attributes: { plan_name: 'Business', stripe_customer_id: stripe_customer_id },
          limits: { 'captain_responses' => 1000 }
        )
        allow(Stripe::Customer).to receive(:retrieve).with({ id: stripe_customer_id, expand: ['tax'] }).and_return(stripe_customer)
        allow(Stripe::Invoice).to receive(:create).and_return(stripe_invoice)
        allow(Stripe::InvoiceItem).to receive(:create)
        allow(Stripe::Invoice).to receive(:finalize_invoice)
        allow(Stripe::Invoice).to receive(:retrieve).and_return(Struct.new(:status).new('open'))
        allow(Stripe::Invoice).to receive(:pay)
        allow(Stripe::Billing::CreditGrant).to receive(:create)
      end

      it 'successfully processes topup and returns correct response' do
        post "/enterprise/api/v1/accounts/#{account.id}/topup_checkout",
             headers: admin.create_new_auth_token,
             params: { credits: 1000 },
             as: :json

        expect(response).to have_http_status(:success)
        json_response = JSON.parse(response.body)
        expect(json_response['credits']).to eq(1000)
        expect(json_response['amount']).to eq(20.0)
        expect(json_response['limits']['captain_responses']).to eq(2000)
      end

      it 'returns error when credits parameter is missing' do
        post "/enterprise/api/v1/accounts/#{account.id}/topup_checkout",
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end

      it 'returns error for invalid credits amount' do
        post "/enterprise/api/v1/accounts/#{account.id}/topup_checkout",
             headers: admin.create_new_auth_token,
             params: { credits: 999 },
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end

  describe 'POST /enterprise/api/v1/accounts/{account.id}/toggle_deletion' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/enterprise/api/v1/accounts/#{account.id}/toggle_deletion", as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      context 'when it is an agent' do
        it 'returns unauthorized' do
          post "/enterprise/api/v1/accounts/#{account.id}/toggle_deletion",
               headers: agent.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:unauthorized)
        end
      end

      context 'when deployment environment is not cloud' do
        before do
          # Set deployment environment to something other than cloud
          InstallationConfig.where(name: 'DEPLOYMENT_ENV').first_or_create(value: 'self_hosted')
        end

        it 'returns not found' do
          post "/enterprise/api/v1/accounts/#{account.id}/toggle_deletion",
               headers: admin.create_new_auth_token,
               params: { action_type: 'delete' },
               as: :json

          expect(response).to have_http_status(:not_found)
          expect(JSON.parse(response.body)['error']).to eq('Not found')
        end
      end

      context 'when it is an admin' do
        before do
          # Create the installation config for cloud environment
          InstallationConfig.where(name: 'DEPLOYMENT_ENV').first_or_initialize.update!(value: 'cloud')
        end

        it 'marks the account for deletion and queues the subscription cancellation' do
          post "/enterprise/api/v1/accounts/#{account.id}/toggle_deletion",
               headers: admin.create_new_auth_token,
               params: { action_type: 'delete' },
               as: :json

          expect(response).to have_http_status(:ok)
          expect(account.reload.custom_attributes['marked_for_deletion_at']).to be_present
          expect(account.custom_attributes['marked_for_deletion_reason']).to eq('manual_deletion')
          expect(Enterprise::CancelCloudSubscriptionsJob).to have_been_enqueued.with(account)
        end

        it 'unmarks the account for deletion when action is undelete' do
          # First mark the account for deletion
          account.update!(
            custom_attributes: {
              'marked_for_deletion_at' => 7.days.from_now.iso8601,
              'marked_for_deletion_reason' => 'manual_deletion'
            }
          )

          post "/enterprise/api/v1/accounts/#{account.id}/toggle_deletion",
               headers: admin.create_new_auth_token,
               params: { action_type: 'undelete' },
               as: :json

          expect(response).to have_http_status(:ok)
          expect(account.reload.custom_attributes['marked_for_deletion_at']).to be_nil
          expect(account.custom_attributes['marked_for_deletion_reason']).to be_nil
        end

        it 'returns error for invalid action' do
          post "/enterprise/api/v1/accounts/#{account.id}/toggle_deletion",
               headers: admin.create_new_auth_token,
               params: { action_type: 'invalid' },
               as: :json

          expect(response).to have_http_status(:unprocessable_entity)
          expect(JSON.parse(response.body)['error']).to include('Invalid action_type')
        end

        it 'returns error when action parameter is missing' do
          post "/enterprise/api/v1/accounts/#{account.id}/toggle_deletion",
               headers: admin.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:unprocessable_entity)
          expect(JSON.parse(response.body)['error']).to include('Invalid action_type')
        end
      end
    end
  end

  describe 'GET /enterprise/api/v1/accounts/{account.id}/legal_compliance' do
    let(:path) { "/enterprise/api/v1/accounts/#{account.id}/legal_compliance" }
    let(:dpa_signing_url) { 'https://app.hellosign.com/s/example' }

    before do
      InstallationConfig.where(name: 'CHATWOOT_DPA_SIGNING_URL').delete_all
      InstallationConfig.create!(name: 'CHATWOOT_DPA_SIGNING_URL', value: dpa_signing_url)
    end

    it 'returns unauthorized for unauthenticated users' do
      get path, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    context 'when on Chatwoot Cloud' do
      before { allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true) }

      it 'returns the DPA signing URL to administrators' do
        get path, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body).to eq('dpa_signing_url' => dpa_signing_url, 'billing_help' => nil)
      end

      it 'returns unauthorized for agents' do
        get path, headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'returns a nil DPA signing URL when none is configured' do
        InstallationConfig.where(name: 'CHATWOOT_DPA_SIGNING_URL').delete_all

        get path, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['dpa_signing_url']).to be_nil
      end

      context 'with billing help configured' do
        let(:content) { { 'en' => '**Jane Doe** is your point of contact.', 'pt_BR' => '**Jane Doe** é seu ponto de contato.' } }

        before do
          InstallationConfig.where(name: 'BILLING_HELP').delete_all
          InstallationConfig.create!(name: 'BILLING_HELP', value: content.to_json)
        end

        it 'returns the content in the user locale' do
          account.update!(locale: 'en', custom_attributes: { 'billing_help_enabled' => true })
          admin.update!(ui_settings: { 'locale' => 'pt_BR' })

          get path, headers: admin.create_new_auth_token, as: :json

          expect(response.parsed_body['billing_help']).to eq(content['pt_BR'])
        end

        it 'uses English when the user has no locale, even when the account locale has content' do
          account.update!(locale: 'pt_BR', custom_attributes: { 'billing_help_enabled' => true })

          get path, headers: admin.create_new_auth_token, as: :json

          expect(response.parsed_body['billing_help']).to eq(content['en'])
        end

        { 'missing' => nil, 'empty' => '', 'whitespace-only' => " \t\n" }.each do |state, translation|
          it "falls back to English when the user locale content is #{state}" do
            account.update!(locale: 'pt_BR', custom_attributes: { 'billing_help_enabled' => true })
            admin.update!(ui_settings: { 'locale' => 'fr' })
            InstallationConfig.find_by!(name: 'BILLING_HELP').update!(value: content.merge('fr' => translation).compact.to_json)

            get path, headers: admin.create_new_auth_token, as: :json

            expect(response.parsed_body['billing_help']).to eq(content['en'])
          end

          it "returns no help when the user locale has no content and the English content is #{state}" do
            account.update!(locale: 'pt_BR', custom_attributes: { 'billing_help_enabled' => true })
            admin.update!(ui_settings: { 'locale' => 'fr' })
            InstallationConfig.find_by!(name: 'BILLING_HELP').update!(value: content.merge('en' => translation).compact.to_json)

            get path, headers: admin.create_new_auth_token, as: :json

            expect(response.parsed_body).to eq('billing_help' => nil, 'dpa_signing_url' => dpa_signing_url)
          end
        end

        it 'does not return billing help when the account does not have one enabled' do
          get path, headers: admin.create_new_auth_token, as: :json

          expect(response.parsed_body['billing_help']).to be_nil
        end
      end
    end

    it 'returns not found on self-hosted installations' do
      allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(false)

      get path, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end
end
