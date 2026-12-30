require 'rails_helper'

RSpec.describe 'Integration Hooks API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:dialogflow_settings) { attributes_for(:integrations_hook, :dialogflow).fetch(:settings).merge(region: 'europe-west1') }
  let(:params) { { app_id: 'dialogflow', inbox_id: inbox.id, settings: dialogflow_settings } }

  describe 'Dialogflow credentials' do
    let(:headers) { admin.create_new_auth_token }
    let(:hook) { create(:integrations_hook, :dialogflow, account: account, inbox: inbox) }

    it 'rejects file-backed external account configurations on create' do
      credentials = { type: 'external_account', credential_source: { file: 'unsupported' } }
      settings = dialogflow_settings.merge(credentials: credentials)

      expect do
        post api_v1_account_integrations_hooks_url(account_id: account.id),
             params: { hook: params.merge(settings: settings) }, headers: headers, as: :json
      end.not_to change(Integrations::Hook, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to include(I18n.t('errors.dialogflow.invalid_credentials'))
    end

    it 'rejects non-Google credential URLs on update and preserves the saved key' do
      credentials = dialogflow_settings.fetch(:credentials).merge(token_uri: 'https://example.test/token')
      settings = dialogflow_settings.merge(credentials: credentials)

      expect do
        patch api_v1_account_integrations_hook_url(account_id: account.id, id: hook.id),
              params: { hook: { settings: settings } }, headers: headers, as: :json
      end.not_to(change { hook.reload.settings['credentials'] })

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to include(I18n.t('errors.dialogflow.invalid_credentials'))
    end

    it 'allows disabling an existing invalid hook and re-enabling it with corrected credentials' do
      hook.update_columns(settings: hook.settings.merge('credentials' => {})) # rubocop:disable Rails/SkipsModelValidations
      path = api_v1_account_integrations_hook_url(account_id: account.id, id: hook.id)

      patch path, params: { hook: { status: 'disabled' } }, headers: headers, as: :json
      expect(response).to have_http_status(:success)
      expect(hook.reload).to be_disabled

      patch path, params: { hook: { status: 'enabled' } }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(hook.reload).to be_disabled

      patch path, params: { hook: { status: 'enabled', settings: dialogflow_settings } }, headers: headers, as: :json
      expect(response).to have_http_status(:success)
      expect(hook.reload).to be_enabled
    end
  end

  describe 'existing cross-account hooks' do
    let(:foreign_inbox) { create(:inbox, name: 'Private foreign inbox') }
    let(:hook) { create(:integrations_hook, :dialogflow, account: account, inbox: inbox) }

    before do
      # Reproduce rows accepted before inbox ownership validation was added.
      Integrations::Hook.where(id: hook.id).update_all(inbox_id: foreign_inbox.id) # rubocop:disable Rails/SkipsModelValidations
    end

    it 'hides the foreign inbox in integration responses' do
      get "/api/v1/accounts/#{account.id}/integrations/apps/dialogflow", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(response.body).not_to include(foreign_inbox.name)
      expect(response.parsed_body.fetch('hooks').first.fetch('inbox')).to be_nil
    end

    it 'does not activate the foreign inbox bot or change new conversation routing' do
      expect(foreign_inbox.external_bot_active?).to be false
      expect(create(:conversation, account: foreign_inbox.account, inbox: foreign_inbox).status).to eq('open')
    end

    it 'allows disabling but rejects re-enabling the invalid hook' do
      path = api_v1_account_integrations_hook_url(account_id: account.id, id: hook.id)
      headers = admin.create_new_auth_token

      patch path, params: { hook: { status: 'disabled' } }, headers: headers, as: :json
      expect(response).to have_http_status(:success)
      expect(hook.reload).to be_disabled
      expect(response.body).not_to include(foreign_inbox.name)

      patch path, params: { hook: { status: 'enabled' } }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(hook.reload).to be_disabled

      delete path, headers: headers
      expect(response).to have_http_status(:success)
      expect(Integrations::Hook.exists?(hook.id)).to be false
    end
  end

  describe 'foreign inbox bot configuration' do
    it 'returns the same error for an Agent Bot inbox and a nonexistent inbox' do
      foreign_inbox = create(:inbox)
      create(:agent_bot_inbox, inbox: foreign_inbox, agent_bot: create(:agent_bot, account: foreign_inbox.account))
      headers = admin.create_new_auth_token

      get api_v1_account_inbox_url(account_id: account.id, id: foreign_inbox.id), headers: headers, as: :json
      expect(response).to have_http_status(:not_found)

      post api_v1_account_integrations_hooks_url(account_id: account.id),
           params: { hook: params.merge(inbox_id: foreign_inbox.id) }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      foreign_response = response.parsed_body

      post api_v1_account_integrations_hooks_url(account_id: account.id),
           params: { hook: params.merge(inbox_id: Inbox.maximum(:id) + 1) }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(foreign_response).to eq(response.parsed_body)
      expect(foreign_response.to_s).not_to include('Agent Bot')
    end
  end

  describe 'WooCommerce hooks' do
    before { account.enable_features!('woocommerce_integration') }

    it 'rejects creation through the generic hooks API' do
      expect do
        post api_v1_account_integrations_hooks_url(account_id: account.id),
             params: { app_id: 'woocommerce' }, headers: admin.create_new_auth_token, as: :json
      end.not_to change(Integrations::Hook, :count)
      expect(response).to have_http_status(:not_found)
    end

    it 'rejects updates and deletion through generic hook endpoints' do
      hook = create(:integrations_hook, :woocommerce, account: account)
      path = "/api/v1/accounts/#{account.id}/integrations/hooks/#{hook.id}"
      headers = admin.create_new_auth_token
      patch path, params: { status: 'disabled' }, headers: headers, as: :json
      expect(response).to have_http_status(:not_found)
      expect(hook.reload).to be_enabled
      delete path, headers: headers
      expect(response).to have_http_status(:not_found)
      expect(Integrations::Hook.exists?(hook.id)).to be true
    end
  end

  describe 'Stripe hooks' do
    before do
      account.enable_features!('stripe_integration')
      allow(Integrations::Stripe::Oauth).to receive(:configured?).and_return(true)
    end

    it 'rejects creation outside OAuth even when Stripe is available' do
      expect do
        post api_v1_account_integrations_hooks_url(account_id: account.id),
             params: { app_id: 'stripe' }, headers: admin.create_new_auth_token, as: :json
      end.not_to change(Integrations::Hook, :count)
      expect(response).to have_http_status(:not_found)
    end

    it 'rejects updates and deletion through generic hook endpoints' do
      hook = create(:integrations_hook, app_id: 'stripe', account: account)
      path = "/api/v1/accounts/#{account.id}/integrations/hooks/#{hook.id}"
      headers = admin.create_new_auth_token
      patch path, params: { status: 'disabled' }, headers: headers, as: :json
      expect(response).to have_http_status(:not_found)
      expect(hook.reload).to be_enabled
      delete path, headers: headers
      expect(response).to have_http_status(:not_found)
      expect(Integrations::Hook.exists?(hook.id)).to be true
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/integrations/hooks' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post api_v1_account_integrations_hooks_url(account_id: account.id),
             params: params,
             as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'return unauthorized if agent' do
        post api_v1_account_integrations_hooks_url(account_id: account.id),
             params: params,
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'creates hooks if admin' do
        post api_v1_account_integrations_hooks_url(account_id: account.id),
             params: params,
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        data = response.parsed_body
        expect(data['app_id']).to eq params[:app_id]
      end

      it 'rejects a future inbox ID before it can attach to another account' do
        victim_account = create(:account)
        headers = admin.create_new_auth_token
        next_inbox_id = inbox.id + 1

        expect do
          post api_v1_account_integrations_hooks_url(account_id: account.id),
               params: { hook: params.merge(inbox_id: next_inbox_id) }, headers: headers, as: :json
        end.not_to change(Integrations::Hook, :count)

        expect(response).to have_http_status(:unprocessable_entity)
        victim_inbox = create(:inbox, account: victim_account)
        expect(victim_inbox.id).to eq(next_inbox_id)
        expect(victim_inbox.external_bot_active?).to be false
        expect(create(:conversation, account: victim_account, inbox: victim_inbox).status).to eq('open')
      end

      it 'rejects a foreign inbox without exposing it or changing its bot routing' do
        victim_inbox = create(:inbox, name: 'Private victim inbox')
        headers = admin.create_new_auth_token

        get api_v1_account_inbox_url(account_id: account.id, id: victim_inbox.id), headers: headers, as: :json
        expect(response).to have_http_status(:not_found)

        expect do
          post api_v1_account_integrations_hooks_url(account_id: account.id),
               params: { hook: params.merge(inbox_id: victim_inbox.id) }, headers: headers, as: :json
        end.not_to change(Integrations::Hook, :count)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['message']).to include('Inbox must belong to the same account as the hook')
        expect(response.parsed_body.to_s).not_to include(victim_inbox.name)
        expect(victim_inbox.reload.external_bot_active?).to be false
        expect(create(:conversation, account: victim_inbox.account, inbox: victim_inbox).status).to eq('open')
      end

      it 'validates Cloudflare RealtimeKit credentials before creating the hook' do
        allow(Integrations::Cloudflare::RealtimeKitCredentialsValidator).to receive(:validate)
          .and_return(Integrations::Cloudflare::RealtimeKitCredentialsValidator::Result.new(false, :invalid_api_token))

        post api_v1_account_integrations_hooks_url(account_id: account.id),
             params: { app_id: 'dyte', settings: { account_id: 'bad', app_id: 'bad', api_token: 'bad' } },
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['message']).to include(I18n.t('errors.cloudflare.realtimekit.invalid_api_token'))
      end

      it 'does not create Shopify hooks when the installation switch is disabled' do
        InstallationConfig.where(name: 'ENABLE_SHOPIFY_INTEGRATION').first_or_initialize.update!(value: false)

        expect do
          post api_v1_account_integrations_hooks_url(account_id: account.id),
               params: { hook: { app_id: 'shopify' } },
               headers: admin.create_new_auth_token,
               as: :json
        end.not_to change(Integrations::Hook, :count)

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe 'PATCH /api/v1/accounts/{account.id}/integrations/hooks/{hook_id}' do
    let(:hook) { create(:integrations_hook, account: account) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        patch api_v1_account_integrations_hook_url(account_id: account.id, id: hook.id),
              params: params,
              as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'return unauthorized if agent' do
        patch api_v1_account_integrations_hook_url(account_id: account.id, id: hook.id),
              params: params,
              headers: agent.create_new_auth_token,
              as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'updates hook if admin' do
        patch api_v1_account_integrations_hook_url(account_id: account.id, id: hook.id),
              params: params,
              headers: admin.create_new_auth_token,
              as: :json

        expect(response).to have_http_status(:success)
        data = response.parsed_body
        expect(data['app_id']).to eq 'slack'
      end

      it 'does not update Shopify hooks when the account feature is disabled' do
        shopify_hook = create(:integrations_hook, :shopify, account: account)
        InstallationConfig.where(name: 'ENABLE_SHOPIFY_INTEGRATION').first_or_initialize.update!(value: true)

        patch api_v1_account_integrations_hook_url(account_id: account.id, id: shopify_hook.id),
              params: { hook: { status: 'disabled' } },
              headers: admin.create_new_auth_token,
              as: :json

        expect(response).to have_http_status(:not_found)
        expect(shopify_hook.reload).to be_enabled
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/integrations/hooks/{hook_id}/process_event' do
    let(:hook) { create(:integrations_hook, account: account) }
    let(:params) { { event: 'rephrase', payload: { test: 'test' } } }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post process_event_api_v1_account_integrations_hook_url(account_id: account.id, id: hook.id),
             params: params,
             as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'will process the events' do
        post process_event_api_v1_account_integrations_hook_url(account_id: account.id, id: hook.id),
             params: params,
             headers: agent.create_new_auth_token,
             as: :json
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq 'No processor found'
      end
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/integrations/hooks/{hook_id}' do
    let(:hook) { create(:integrations_hook, account: account) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        delete api_v1_account_integrations_hook_url(account_id: account.id, id: hook.id),
               as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'return unauthorized if agent' do
        delete api_v1_account_integrations_hook_url(account_id: account.id, id: hook.id),
               headers: agent.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'updates hook if admin' do
        delete api_v1_account_integrations_hook_url(account_id: account.id, id: hook.id),
               headers: admin.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:success)
        expect(Integrations::Hook.exists?(hook.id)).to be false
      end

      it 'does not delete Shopify hooks when the account feature is disabled' do
        shopify_hook = create(:integrations_hook, :shopify, account: account)
        InstallationConfig.where(name: 'ENABLE_SHOPIFY_INTEGRATION').first_or_initialize.update!(value: true)

        delete api_v1_account_integrations_hook_url(account_id: account.id, id: shopify_hook.id),
               headers: admin.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:not_found)
        expect(Integrations::Hook.exists?(shopify_hook.id)).to be true
      end
    end
  end
end
