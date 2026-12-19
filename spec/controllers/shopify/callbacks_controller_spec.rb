require 'rails_helper'

RSpec.describe Shopify::CallbacksController, type: :request do
  include_context 'with Shopify credential encryption'

  let(:account) { create(:account) }
  let(:code) { SecureRandom.hex(10) }
  let(:state) { 'header.payload.signature' }
  let(:shop) { 'my-store.myshopify.com' }
  let(:host) { 'YWRtaW4uc2hvcGlmeS5jb20vc3RvcmUvbXktc3RvcmU=' }
  let(:client_secret) { 'test_secret_key_1234567890' }
  let(:frontend_url) { 'http://www.example.com' }
  let(:shopify_redirect_uri) { "#{frontend_url}/app/accounts/#{account.id}/settings/integrations/shopify" }
  let(:oauth_client) { instance_double(OAuth2::Client) }
  let(:auth_code_strategy) { instance_double(OAuth2::Strategy::AuthCode) }
  let(:token_response) do
    instance_double(
      OAuth2::AccessToken,
      response: instance_double(OAuth2::Response, parsed: response_body),
      token: access_token
    )
  end

  # Helper to compute HMAC for test requests (matches Shopify's algorithm)
  def compute_hmac(params, secret)
    query_string = URI.encode_www_form(params.except(:hmac).sort)
    OpenSSL::HMAC.hexdigest(OpenSSL::Digest.new('SHA256'), secret, query_string)
  end

  def generated_state
    'b' * 32
  end

  describe 'GET /shopify/callback' do
    let(:access_token) { SecureRandom.hex(10) }
    let(:response_body) do
      {
        'access_token' => access_token,
        'refresh_token' => 'test-refresh-token',
        'expires_in' => 3600,
        'refresh_token_expires_in' => 7_776_000,
        'scope' => 'read_products,write_products'
      }
    end

    before do
      allow(Redis::SecureStorage).to receive(:ensure_encryption_configured!)
      stub_const('ENV', ENV.to_hash.merge('FRONTEND_URL' => frontend_url))
      account.enable_features!('shopify_integration')
      InstallationConfig.where(name: 'ENABLE_SHOPIFY_INTEGRATION').first_or_initialize.update!(value: true)
    end

    shared_context 'with stubbed account' do
      before do
        allow(described_class).to receive(:new).and_wrap_original do |original, *args|
          controller = original.call(*args)
          allow(controller).to receive(:verify_shopify_token).and_return(account.id)
          allow(controller).to receive(:oauth_client).and_return(oauth_client)
          allow(controller).to receive(:client_secret).and_return(client_secret)
          controller
        end
        allow(Account).to receive(:find).and_return(account)

        allow(oauth_client).to receive(:auth_code).and_return(auth_code_strategy)
      end
    end

    context 'when successful' do
      include_context 'with stubbed account'
      before do
        allow(auth_code_strategy).to receive(:get_token).and_return(token_response)
        stub_request(:post, "https://#{shop}/admin/oauth/access_token")
          .to_return(
            status: 200,
            body: response_body.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )
      end

      it 'creates a new integration hook' do
        params = { code: code, host: host, state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)

        expect do
          get shopify_callback_path, params: params
        end.to change(Integrations::Hook, :count).by(1)

        hook = Integrations::Hook.last
        expect(auth_code_strategy).to have_received(:get_token).with(code, redirect_uri: "#{frontend_url}/shopify/callback", expiring: 1)
        expect(hook).to have_attributes(access_token: access_token, shopify_refresh_token: 'test-refresh-token',
                                        app_id: 'shopify', status: 'enabled', reference_id: shop)
        expect(hook.settings).to include(
          'scope' => 'read_products,write_products',
          'connected_at' => be_present,
          'installation_id' => match(/\A[0-9a-f-]{36}\z/)
        )
        expect(response).to redirect_to(shopify_redirect_uri)
      end

      [true, false].each do |same_account|
        it "allows public authorization with unfinished custom setup in #{same_account ? 'the same' : 'another'} account" do
          skip('encryption keys missing; see run_mfa_spec workflow') unless Chatwoot.encryption_configured?

          custom_account = same_account ? account : create(:account)
          Shopify::CustomApp.create!(
            account: custom_account, shop_domain: shop, client_id: 'custom-client', client_secret: 'custom-secret', enabled: true,
            install_url: 'https://admin.shopify.com/store/my-store/oauth/install_custom_app?client_id=custom-client&signature=unverified'
          )
          params = { code: code, host: host, state: state, shop: shop }
          params[:hmac] = compute_hmac(params, client_secret)

          expect { get shopify_callback_path, params: params }.to change(Integrations::Hook, :count).by(1)
          expect(response).to redirect_to(shopify_redirect_uri)
          expect(account.hooks.find_by!(app_id: 'shopify').access_token).to eq(access_token)
        end
      end

      it 'preserves a connected custom app when the public callback is used' do
        skip('encryption keys missing; see run_mfa_spec workflow') unless Chatwoot.encryption_configured?

        custom_app = Shopify::CustomApp.create!(
          account: account, shop_domain: shop, client_id: 'custom-client', client_secret: 'custom-secret', enabled: true,
          install_url: 'https://admin.shopify.com/store/my-store/oauth/install_custom_app?client_id=custom-client&signature=verified'
        )
        hook = create(:integrations_hook, :shopify, account: account, reference_id: shop,
                                                    access_token: 'custom-token', settings: { custom_app_id: custom_app.id })
        params = { code: code, host: host, state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)

        get shopify_callback_path, params: params

        expect(response).to redirect_to("#{shopify_redirect_uri}?error=true")
        expect(auth_code_strategy).not_to have_received(:get_token)
        expect(hook.reload.access_token).to eq('custom-token')
      end

      it 'reconnects a retained hook and ignores an older uninstall' do
        hook = create(:integrations_hook, app_id: 'shopify', account: account, reference_id: shop)
        hook.update!(status: :disabled, access_token: nil, settings: {})
        params = { code: code, state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)
        expect do
          get shopify_callback_path, params: params
        end.not_to change(Integrations::Hook, :count)
        expect(hook.reload).to be_enabled
        expect(hook.access_token).to eq(access_token)
        expect(Shopify::UninstallationService.new(hook: hook, occurred_at: 2.days.ago).perform).to eq(:stale)
        expect(hook.reload).to be_enabled
      end
    end

    context 'when the account feature is disabled' do
      include_context 'with stubbed account'

      before do
        account.disable_features('shopify_integration')
      end

      it 'does not exchange the OAuth code or create a hook' do
        params = { code: code, state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)

        expect(auth_code_strategy).not_to receive(:get_token)

        expect do
          get shopify_callback_path, params: params
        end.not_to change(Integrations::Hook, :count)

        expect(response).to redirect_to("#{shopify_redirect_uri}?error=true")
      end
    end

    context 'when the installation switch is disabled' do
      before do
        allow(described_class).to receive(:new).and_wrap_original do |original, *args|
          controller = original.call(*args)
          allow(controller).to receive(:verify_shopify_token).and_return(nil)
          controller
        end
        InstallationConfig.where(name: 'ENABLE_SHOPIFY_INTEGRATION').first_or_initialize.update!(value: false)
      end

      it 'does not exchange the OAuth code or store a pending install' do
        params = { code: code, state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)

        expect(OAuth2::Client).not_to receive(:new)
        expect(Shopify::PendingInstallation).not_to receive(:create)

        get shopify_callback_path, params: params

        expect(response).to redirect_to("#{frontend_url}?error=true")
      end
    end

    context 'when the code is missing' do
      include_context 'with stubbed account'
      before do
        allow(auth_code_strategy).to receive(:get_token).and_raise(StandardError)
        stub_request(:post, "https://#{shop}/admin/oauth/access_token")
          .to_return(status: 400, body: { error: 'invalid_grant' }.to_json)
      end

      it 'redirects to the shopify_redirect_uri with error' do
        params = { state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)

        get shopify_callback_path, params: params
        expect(response).to redirect_to("#{shopify_redirect_uri}?error=true")
      end
    end

    context 'when the token is invalid' do
      include_context 'with stubbed account'
      before do
        allow(auth_code_strategy).to receive(:get_token).and_raise(
          OAuth2::Error.new(
            OpenStruct.new(
              parsed: { 'error' => 'invalid_grant' },
              status: 400
            )
          )
        )

        stub_request(:post, "https://#{shop}/admin/oauth/access_token")
          .to_return(status: 400, body: { error: 'invalid_grant' }.to_json)
      end

      it 'redirects to the shopify_redirect_uri with error' do
        params = { code: code, state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)

        get shopify_callback_path, params: params
        expect(response).to redirect_to("#{shopify_redirect_uri}?error=true")
      end
    end

    context 'when Shopify initiates the installation' do
      let(:state) { SecureRandom.hex(16) }

      before do
        @generated_state = 'b' * 32
        # rubocop:disable RSpec/AnyInstance, RSpec/DescribedClass
        # Explicit class name and any_instance required for parallel CI stability
        allow_any_instance_of(Shopify::CallbacksController).to receive(:verify_shopify_token).and_return(nil)
        allow_any_instance_of(Shopify::CallbacksController).to receive(:oauth_client).and_return(oauth_client)
        allow_any_instance_of(Shopify::CallbacksController).to receive(:client_secret).and_return(client_secret)
        # rubocop:enable RSpec/AnyInstance, RSpec/DescribedClass
        allow(oauth_client).to receive(:auth_code).and_return(auth_code_strategy)
        allow(auth_code_strategy).to receive(:get_token).and_return(token_response)
        Redis::SecureStorage.set(
          "shopify_oauth_state:#{state}",
          { shop: shop, pending_installation_generation: 0 },
          10.minutes
        )
      end

      after { Redis::SecureStorage.delete("shopify_oauth_state:#{state}") }

      it 'exchanges the code and redirects to signup with a pending install token' do
        params = { code: code, host: host, state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)
        pending_install_token = SecureRandom.hex(16)

        expect(Shopify::PendingInstallation).to receive(:create).with(
          access_token: access_token,
          shop: shop,
          scope: 'read_products,write_products',
          token_metadata: {
            'refresh_token' => 'test-refresh-token',
            'access_token_expires_at' => be_within(2).of(1.hour.from_now.to_i),
            'refresh_token_expires_at' => be_within(2).of(90.days.from_now.to_i)
          },
          shop_generation: 0
        ).and_return(pending_install_token)

        get shopify_callback_path, params: params
        expect(response).to redirect_to(
          "#{frontend_url}/app/auth/signup?shopify_pending_install=#{pending_install_token}"
        )
      end
    end

    context 'when a Shopify-billed account is reinstalled' do
      let(:state) { SecureRandom.hex(16) }

      let(:shopify_account) do
        create(
          :account,
          internal_attributes: {
            'billing_provider' => 'shopify',
            'signup_source' => 'shopify'
          },
          custom_attributes: {
            'subscription_status' => 'expired',
            'shopify_subscription_snapshot' => {
              'state' => 'expired',
              'plan_handles' => [],
              'shop_domain' => shop
            }
          }
        )
      end

      before do
        shopify_account.enable_features!('shopify_integration')
        allow(described_class).to receive(:new).and_wrap_original do |original, *args|
          controller = original.call(*args)
          allow(controller).to receive(:verify_shopify_token).and_return(nil)
          allow(controller).to receive(:oauth_client).and_return(oauth_client)
          allow(controller).to receive(:client_secret).and_return(client_secret)
          controller
        end
        allow(oauth_client).to receive(:auth_code).and_return(auth_code_strategy)
        allow(auth_code_strategy).to receive(:get_token).and_return(token_response)
        Redis::SecureStorage.set(
          "shopify_oauth_state:#{state}",
          { shop: shop, pending_installation_generation: 0 },
          10.minutes
        )
      end

      after do
        Redis::SecureStorage.delete("shopify_oauth_state:#{state}")
        Redis::Alfred.delete("shopify_pending_install_generation:#{shop}")
      end

      it 'rejects an OAuth state invalidated before reconnecting the account' do
        Shopify::PendingInstallation.invalidate_shop!(shop: shop)
        params = { code: code, state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)

        expect do
          get shopify_callback_path, params: params
        end.not_to change(Integrations::Hook, :count)

        expect(auth_code_strategy).not_to have_received(:get_token)
        expect(response).to redirect_to("#{frontend_url}?error=true")
      end

      it 'reactivates a retained hook and redirects to billing' do
        previous_installation_id = SecureRandom.uuid
        hook = create(
          :integrations_hook,
          :shopify,
          account: shopify_account,
          reference_id: shop,
          status: :disabled,
          access_token: nil,
          settings: {
            'connected_at' => 1.day.ago.utc.iso8601(6),
            'installation_id' => previous_installation_id
          }
        )
        params = { code: code, state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)

        expect(Shopify::PendingInstallation).not_to receive(:create)

        get shopify_callback_path, params: params

        expect(hook.reload).to have_attributes(
          status: 'enabled',
          access_token: access_token
        )
        expect(hook.settings).to include(
          'scope' => 'read_products,write_products',
          'connected_at' => be_present,
          'installation_id' => match(/\A[0-9a-f-]{36}\z/)
        )
        expect(hook.settings['installation_id']).not_to eq(previous_installation_id)
        expect(response).to redirect_to(
          "#{frontend_url}/app/accounts/#{shopify_account.id}/settings/billing?shop=#{shop}"
        )
      end

      it 'recreates the hook from the retained billing snapshot after privacy cleanup' do
        params = { code: code, state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)

        expect do
          get shopify_callback_path, params: params
        end.to change { shopify_account.hooks.where(app_id: 'shopify').count }.by(1)

        recreated_hook = shopify_account.hooks.find_by!(app_id: 'shopify')
        expect(recreated_hook).to have_attributes(
          status: 'enabled',
          access_token: access_token,
          reference_id: shop
        )
        expect(recreated_hook.settings).to include(
          'scope' => 'read_products,write_products',
          'connected_at' => be_present,
          'installation_id' => match(/\A[0-9a-f-]{36}\z/)
        )
        expect(response).to redirect_to(
          "#{frontend_url}/app/accounts/#{shopify_account.id}/settings/billing?shop=#{shop}"
        )
      end

      it 'recreates a hook deleted while the OAuth code is being exchanged' do
        hook = create(
          :integrations_hook,
          :shopify,
          account: shopify_account,
          reference_id: shop,
          status: :disabled,
          access_token: nil
        )
        allow(auth_code_strategy).to receive(:get_token) do
          hook.destroy!
          token_response
        end
        params = { code: code, state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)

        get shopify_callback_path, params: params

        replacement_hook = shopify_account.hooks.find_by!(app_id: 'shopify')
        expect(replacement_hook.id).not_to eq(hook.id)
        expect(replacement_hook).to have_attributes(
          status: 'enabled',
          access_token: access_token,
          reference_id: shop
        )
        expect(response).to redirect_to(
          "#{frontend_url}/app/accounts/#{shopify_account.id}/settings/billing?shop=#{shop}"
        )
      end

      it 'recreates a hook deleted while the reconnect lock is being acquired' do
        hook = create(
          :integrations_hook,
          :shopify,
          account: shopify_account,
          reference_id: shop,
          status: :disabled,
          access_token: nil
        )
        deleted = false
        # rubocop:disable RSpec/AnyInstance
        allow_any_instance_of(Integrations::Hook).to receive(:with_lock).and_wrap_original do |original, *args, &block|
          if original.receiver.id == hook.id && !deleted
            deleted = true
            hook.delete
            raise ActiveRecord::RecordNotFound
          end

          original.call(*args, &block)
        end
        # rubocop:enable RSpec/AnyInstance
        params = { code: code, state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)

        get shopify_callback_path, params: params

        replacement_hook = shopify_account.hooks.find_by!(app_id: 'shopify')
        expect(replacement_hook.id).not_to eq(hook.id)
        expect(replacement_hook).to have_attributes(
          status: 'enabled',
          access_token: access_token,
          reference_id: shop
        )
        expect(response).to redirect_to(
          "#{frontend_url}/app/accounts/#{shopify_account.id}/settings/billing?shop=#{shop}"
        )
      end

      it 'does not exchange the OAuth code when the account feature is disabled' do
        create(:integrations_hook, :shopify, account: shopify_account, reference_id: shop)
        shopify_account.disable_features!('shopify_integration')
        params = { code: code, state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)

        expect(auth_code_strategy).not_to receive(:get_token)

        get shopify_callback_path, params: params

        expect(response).to redirect_to(
          "#{frontend_url}/app/accounts/#{shopify_account.id}/settings/integrations/shopify?error=true"
        )
      end

      it 'rejects a callback whose OAuth state is not stored' do
        Redis::SecureStorage.delete("shopify_oauth_state:#{state}")
        params = { code: code, host: host, state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)

        get shopify_callback_path, params: params

        expect(response).to redirect_to("#{frontend_url}?error=true")
        expect(auth_code_strategy).not_to have_received(:get_token)
      end
    end

    context 'when Shopify opens the app URL before authorization' do
      let(:authorization_url) { "https://#{shop}/admin/oauth/authorize?client_id=test" }

      before do
        # rubocop:disable RSpec/AnyInstance, RSpec/DescribedClass
        allow_any_instance_of(Shopify::CallbacksController).to receive(:verify_shopify_token).and_return(nil)
        allow_any_instance_of(Shopify::CallbacksController).to receive(:oauth_client).and_return(oauth_client)
        allow_any_instance_of(Shopify::CallbacksController).to receive(:client_secret).and_return(client_secret)
        # rubocop:enable RSpec/AnyInstance, RSpec/DescribedClass
        allow(SecureRandom).to receive(:hex).with(16).and_return(generated_state)
        allow(oauth_client).to receive(:auth_code).and_return(auth_code_strategy)
        allow(auth_code_strategy).to receive(:authorize_url).and_return(authorization_url)
      end

      after { Redis::SecureStorage.delete("shopify_oauth_state:#{generated_state}") }

      it 'starts OAuth with a stored nonce instead of exchanging a missing code' do
        params = { host: host, shop: shop, timestamp: Time.current.to_i.to_s }
        params[:hmac] = compute_hmac(params, client_secret)

        get shopify_callback_path, params: params

        expect(response).to redirect_to(authorization_url)
        expect(auth_code_strategy).to have_received(:authorize_url).with(
          redirect_uri: "#{frontend_url}/shopify/callback",
          scope: Shopify::IntegrationHelper::REQUIRED_SCOPES.join(','),
          state: generated_state
        )
        expect(JSON.parse(Redis::SecureStorage.get("shopify_oauth_state:#{generated_state}"))).to eq(
          'shop' => shop,
          'pending_installation_generation' => 0
        )
      end

      it 'reauthorizes an enabled hook when required scopes are missing' do
        create(
          :integrations_hook,
          :shopify,
          account: account,
          reference_id: shop,
          access_token: 'existing-token',
          settings: { 'scope' => 'read_customers,read_orders' }
        )
        params = { host: host, shop: shop, timestamp: Time.current.to_i.to_s }
        params[:hmac] = compute_hmac(params, client_secret)

        get shopify_callback_path, params: params

        expect(response).to redirect_to(authorization_url)
        expect(auth_code_strategy).to have_received(:authorize_url)
      end

      it 'reuses an enabled hook whose granted scopes cover every requirement' do
        create(
          :integrations_hook,
          :shopify,
          account: account,
          reference_id: shop,
          access_token: 'existing-token',
          settings: { 'scope' => Shopify::IntegrationHelper::REQUIRED_SCOPES.join(',') }
        )
        params = { host: host, shop: shop, timestamp: Time.current.to_i.to_s }
        params[:hmac] = compute_hmac(params, client_secret)

        get shopify_callback_path, params: params

        expect(response).to redirect_to(shopify_redirect_uri)
        expect(auth_code_strategy).not_to have_received(:authorize_url)
      end
    end

    context 'when cleanup completes during the OAuth exchange' do
      let(:state) { SecureRandom.hex(16) }

      before do
        allow(described_class).to receive(:new).and_wrap_original do |original, *args|
          controller = original.call(*args)
          allow(controller).to receive(:verify_shopify_token).and_return(nil)
          allow(controller).to receive(:oauth_client).and_return(oauth_client)
          allow(controller).to receive(:client_secret).and_return(client_secret)
          controller
        end
        allow(oauth_client).to receive(:auth_code).and_return(auth_code_strategy)
        Redis::SecureStorage.set("shopify_oauth_state:#{state}", { shop: shop }, 10.minutes)
      end

      after { Redis::SecureStorage.delete("shopify_oauth_state:#{state}") }

      it 'does not restore the hook from the older callback' do
        hook = create(:integrations_hook, :shopify, account: account, reference_id: shop)
        allow(auth_code_strategy).to receive(:get_token) do
          Shopify::UninstallationService.new(hook: hook, occurred_at: Time.current).perform
          token_response
        end
        params = { code: code, state: state, shop: shop }
        params[:hmac] = compute_hmac(params, client_secret)

        get shopify_callback_path, params: params

        expect(account.hooks.where(app_id: 'shopify')).to be_empty
        expect(response).to redirect_to("#{shopify_redirect_uri}?error=true")
      end
    end
  end
end
