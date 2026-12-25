require 'rails_helper'

RSpec.describe 'DeviseOverrides::OmniauthCallbacksController', type: :request do
  let(:account_builder) { double }
  let(:user_double) { object_double(:user) }
  let(:email_validation_service) { instance_double(Account::SignUpEmailValidationService) }

  def set_omniauth_config(for_email = 'test@example.com')
    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: 'google',
      uid: '123545',
      info: {
        name: 'test',
        email: for_email,
        image: 'https://example.com/image.jpg'
      }
    )
  end

  before do
    allow(Account::SignUpEmailValidationService).to receive(:new).and_return(email_validation_service)
  end

  describe '#omniauth_sucess' do
    before do
      GlobalConfig.clear_cache
    end

    it 'allows signup' do
      with_modified_env ENABLE_ACCOUNT_SIGNUP: 'true', FRONTEND_URL: 'http://www.example.com' do
        set_omniauth_config('test_not_preset@example.com')
        allow(AccountBuilder).to receive(:new).and_return(account_builder)
        allow(account_builder).to receive(:perform).and_return(user_double)
        allow(Avatar::AvatarFromUrlJob).to receive(:perform_later).and_return(true)
        allow(email_validation_service).to receive(:perform).and_return(true)

        get '/omniauth/google_oauth2/callback'

        # expect a 302 redirect to auth/google_oauth2/callback
        expect(response).to redirect_to('http://www.example.com/auth/google_oauth2/callback')
        follow_redirect!

        expect(AccountBuilder).to have_received(:new).with({
                                                             account_name: 'example',
                                                             user_full_name: 'test',
                                                             email: 'test_not_preset@example.com',
                                                             locale: I18n.locale,
                                                             confirmed: nil
                                                           })
        expect(account_builder).to have_received(:perform)
      end
    end

    it 'blocks personal accounts signup' do
      with_modified_env ENABLE_ACCOUNT_SIGNUP: 'true', FRONTEND_URL: 'http://www.example.com' do
        set_omniauth_config('personal@gmail.com')
        allow(email_validation_service).to receive(:perform).and_raise(CustomExceptions::Account::InvalidEmail.new({ valid: false, disposable: nil }))

        get '/omniauth/google_oauth2/callback'

        # expect a 302 redirect to auth/google_oauth2/callback
        expect(response).to redirect_to('http://www.example.com/auth/google_oauth2/callback')
        follow_redirect!

        # expect a 302 redirect to app/login with error disallowing personal accounts
        expect(response).to redirect_to(%r{/app/login\?error=business-account-only$})
      end
    end

    it 'blocks personal accounts signup with different Gmail case variations' do
      with_modified_env ENABLE_ACCOUNT_SIGNUP: 'true', FRONTEND_URL: 'http://www.example.com' do
        # Test different case variations of Gmail
        ['personal@Gmail.com', 'personal@GMAIL.com', 'personal@Gmail.COM'].each do |email|
          set_omniauth_config(email)
          allow(email_validation_service).to receive(:perform).and_raise(CustomExceptions::Account::InvalidEmail.new({ valid: false,
                                                                                                                       disposable: nil }))

          get '/omniauth/google_oauth2/callback'

          # expect a 302 redirect to auth/google_oauth2/callback
          expect(response).to redirect_to('http://www.example.com/auth/google_oauth2/callback')
          follow_redirect!

          # expect a 302 redirect to app/login with error disallowing personal accounts
          expect(response).to redirect_to(%r{/app/login\?error=business-account-only$})
        end
      end
    end

    # This test does not affect line coverage, but it is important to ensure that the logic
    # does not allow any signup if the ENV explicitly disables it
    it 'blocks signup if ENV disabled' do
      with_modified_env ENABLE_ACCOUNT_SIGNUP: 'false', FRONTEND_URL: 'http://www.example.com' do
        set_omniauth_config('does-not-exist-for-sure@example.com')
        allow(email_validation_service).to receive(:perform).and_return(true)

        get '/omniauth/google_oauth2/callback'

        # expect a 302 redirect to auth/google_oauth2/callback
        expect(response).to redirect_to('http://www.example.com/auth/google_oauth2/callback')
        follow_redirect!

        # expect a 302 redirect to app/login with error disallowing signup
        expect(response).to redirect_to(%r{/app/login\?error=no-account-found$})
      end
    end

    it 'blocks signup if config is stored as boolean false' do
      GlobalConfig.clear_cache
      InstallationConfig.where(name: 'ENABLE_ACCOUNT_SIGNUP').delete_all
      InstallationConfig.create!(name: 'ENABLE_ACCOUNT_SIGNUP', value: false, locked: false)

      with_modified_env FRONTEND_URL: 'http://www.example.com' do
        set_omniauth_config('does-not-exist-for-sure@example.com')
        allow(email_validation_service).to receive(:perform).and_return(true)

        get '/omniauth/google_oauth2/callback'

        expect(response).to redirect_to('http://www.example.com/auth/google_oauth2/callback')
        follow_redirect!
        expect(response).to redirect_to(%r{/app/login\?error=no-account-found$})
      end
    ensure
      InstallationConfig.where(name: 'ENABLE_ACCOUNT_SIGNUP').delete_all
      GlobalConfig.clear_cache
    end

    context 'with a Shopify pending installation' do
      let(:pending_token) { 'a' * 32 }
      let(:redirect_url) { "settings/integrations/shopify?shopify_pending_install=#{pending_token}" }
      let(:shopify_signup_service) { instance_double(Shopify::SignupService) }
      let(:shopify_user) { create(:user, email: 'created-shopify@example.com') }
      let(:shopify_account) { create(:account) }

      before do
        set_omniauth_config('new-shopify@example.com')
        allow(email_validation_service).to receive(:perform).and_return(true)
        allow(Shopify::FeatureGate).to receive(:enabled?).and_return(true)
        allow(Shopify::PendingInstallation).to receive(:pending?).with(token: pending_token).and_return(true)
        allow(Shopify::SignupService).to receive(:new).and_return(shopify_signup_service)
        allow(shopify_signup_service).to receive(:perform).and_return([shopify_user, shopify_account])
        allow(Avatar::AvatarFromUrlJob).to receive(:perform_later)
      end

      it 'allows a valid installation when public signup is disabled and uses the Shopify service' do
        with_modified_env ENABLE_ACCOUNT_SIGNUP: 'false', FRONTEND_URL: 'http://www.example.com' do
          post '/omniauth/google_oauth2', params: { redirect_url: redirect_url }
          get '/omniauth/google_oauth2/callback'
          follow_redirect!

          expect(Shopify::SignupService).to have_received(:new).with(hash_including(shopify_pending_install_token: pending_token))
          expect(shopify_signup_service).to have_received(:perform)
          expect(response).to redirect_to(%r{/app/auth/password/edit\?config=default&reset_password_token=.+})
        end
      end

      it 'uses the Shopify service when public signup is enabled too' do
        with_modified_env ENABLE_ACCOUNT_SIGNUP: 'true', FRONTEND_URL: 'http://www.example.com' do
          post '/omniauth/google_oauth2', params: { redirect_url: redirect_url }
          get '/omniauth/google_oauth2/callback'
          follow_redirect!

          expect(Shopify::SignupService).to have_received(:new).with(hash_including(shopify_pending_install_token: pending_token))
          expect(shopify_signup_service).to have_received(:perform)
        end
      end

      it 'rejects an expired or invalid installation when public signup is disabled' do
        allow(Shopify::PendingInstallation).to receive(:pending?).with(token: pending_token).and_return(false)

        with_modified_env ENABLE_ACCOUNT_SIGNUP: 'false', FRONTEND_URL: 'http://www.example.com' do
          post '/omniauth/google_oauth2', params: { redirect_url: redirect_url }
          get '/omniauth/google_oauth2/callback'
          follow_redirect!

          expect(Shopify::SignupService).not_to have_received(:new)
          expect(response).to redirect_to(%r{/app/login\?error=no-account-found$})
        end
      end

      it 'rejects Shopify signup when its feature is disabled' do
        allow(Shopify::FeatureGate).to receive(:enabled?).and_return(false)

        with_modified_env ENABLE_ACCOUNT_SIGNUP: 'false', FRONTEND_URL: 'http://www.example.com' do
          post '/omniauth/google_oauth2', params: { redirect_url: redirect_url }
          get '/omniauth/google_oauth2/callback'
          follow_redirect!

          expect(Shopify::SignupService).not_to have_received(:new)
          expect(response).to redirect_to(%r{/app/login\?error=no-account-found$})
        end
      end
    end

    it 'carries the redirect url and SSO account id from the sign in request to the login page' do
      with_modified_env FRONTEND_URL: 'http://www.example.com' do
        create(:user, email: 'test@example.com')
        set_omniauth_config('test@example.com')
        redirect_url = 'settings/integrations/shopify'

        post '/omniauth/google_oauth2', params: { redirect_url: redirect_url, sso_account_id: '42' }
        get '/omniauth/google_oauth2/callback'
        follow_redirect!

        query = URI.decode_www_form(URI.parse(response.location).query).to_h
        expect(query).to include('redirect_url' => redirect_url, 'sso_account_id' => '42')
      end
    end

    it 'drops a redirect url and SSO account id that are not allowed' do
      with_modified_env FRONTEND_URL: 'http://www.example.com' do
        create(:user, email: 'test@example.com')
        set_omniauth_config('test@example.com')

        post '/omniauth/google_oauth2', params: { redirect_url: 'https://example.com/redirect', sso_account_id: '0' }
        get '/omniauth/google_oauth2/callback'
        follow_redirect!

        query = URI.decode_www_form(URI.parse(response.location).query).to_h
        expect(query).not_to include('redirect_url', 'sso_account_id')
      end
    end

    it 'allows login' do
      with_modified_env FRONTEND_URL: 'http://www.example.com' do
        create(:user, email: 'test@example.com')
        set_omniauth_config('test@example.com')

        get '/omniauth/google_oauth2/callback'
        # expect a 302 redirect to auth/google_oauth2/callback
        expect(response).to redirect_to('http://www.example.com/auth/google_oauth2/callback')

        follow_redirect!
        expect(response).to redirect_to(%r{/app/login\?email=.+&sso_auth_token=.+$})

        # expect app/login page to respond with 200 and render
        follow_redirect!
        expect(response).to have_http_status(:ok)
      end
    end

    context 'with a Google auth hash too large for the session cookie' do
      before do
        set_omniauth_config('large-auth@example.com')
        OmniAuth.config.mock_auth[:google_oauth2].merge!(
          credentials: { token: 'a' * 2048, expires_at: 1_795_199_038, expires: true },
          info: { name: 'Large Auth', email: 'large-auth@example.com', email_verified: true, image: 'https://example.com/avatar.jpg' }
        )
      end

      it 'stores only the provider and email for an existing user and signs them in' do
        with_modified_env FRONTEND_URL: 'http://www.example.com' do
          create(:user, email: 'large-auth@example.com')

          get '/omniauth/google_oauth2/callback'

          expect(response).to redirect_to('http://www.example.com/auth/google_oauth2/callback')
          expect(session['dta.omniauth.auth']).to eq('provider' => 'google_oauth2', 'info' => { 'email' => 'large-auth@example.com' })

          follow_redirect!
          expect(response).to redirect_to(%r{/app/login\?email=.+&sso_auth_token=.+$})
        end
      end
    end

    it 'keeps the full Google profile in the session for a new sign up' do
      with_modified_env ENABLE_ACCOUNT_SIGNUP: 'true', FRONTEND_URL: 'http://www.example.com' do
        set_omniauth_config('new-google-user@example.com')

        get '/omniauth/google_oauth2/callback'

        expect(session['dta.omniauth.auth'].dig('info', 'image')).to eq('https://example.com/image.jpg')
      end
    end

    # from a line coverage point of view this may seem redundant
    # but to ensure that the logic allows for existing users even if they have a gmail account
    # we need to test this explicitly
    it 'allows personal account login' do
      with_modified_env FRONTEND_URL: 'http://www.example.com' do
        create(:user, email: 'personal-existing@gmail.com')
        set_omniauth_config('personal-existing@gmail.com')

        get '/omniauth/google_oauth2/callback'
        # expect a 302 redirect to auth/google_oauth2/callback
        expect(response).to redirect_to('http://www.example.com/auth/google_oauth2/callback')

        follow_redirect!
        expect(response).to redirect_to(%r{/app/login\?email=.+&sso_auth_token=.+$})

        # expect app/login page to respond with 200 and render
        follow_redirect!
        expect(response).to have_http_status(:ok)
      end
    end

    it 'resets password for an unconfirmed persisted user on OAuth login' do
      with_modified_env FRONTEND_URL: 'http://www.example.com' do
        user = create(:user, email: 'unconfirmed-oauth@example.com', skip_confirmation: false)
        original_password_digest = user.encrypted_password
        set_omniauth_config('unconfirmed-oauth@example.com')

        get '/omniauth/google_oauth2/callback'
        expect(response).to redirect_to('http://www.example.com/auth/google_oauth2/callback')
        follow_redirect!

        user.reload
        expect(user).to be_confirmed
        expect(user.encrypted_password).not_to eq(original_password_digest)
      end
    end
  end

  describe 'Google sign in state' do
    let(:token_url) { 'https://oauth2.googleapis.com/token' }

    before do
      allow(OmniAuth.config).to receive(:test_mode).and_return(false)
      stub_request(:post, token_url).to_return(
        status: 400, body: { error: 'invalid_grant' }.to_json, headers: { 'Content-Type' => 'application/json' }
      )
    end

    def start_sign_in
      post '/omniauth/google_oauth2'
      Rack::Utils.parse_query(URI.parse(response.location).query)
    end

    it 'redirects to Google with a random state stored in the session' do
      query = start_sign_in

      expect(response.location).to start_with('https://accounts.google.com/o/oauth2/auth')
      expect(query['state']).to match(/\A\h{48}\z/)
      expect(session['omniauth.state']).to eq(query['state'])
      expect(query['redirect_uri']).to end_with('/omniauth/google_oauth2/callback')
      expect(query).to include('access_type' => 'online', 'scope' => 'email profile')
    end

    it 'ignores a state sent with the sign in request' do
      post '/omniauth/google_oauth2', params: { state: 'chosen-state' }

      expect(session['omniauth.state']).not_to eq('chosen-state')
    end

    it 'rejects a callback when no sign in was started in this session' do
      get '/omniauth/google_oauth2/callback', params: { code: 'code', state: 'a' * 48 }

      expect(response).to redirect_to('http://www.example.com/auth/sign_in')
      expect(a_request(:post, token_url)).not_to have_been_made
      expect(session['dta.omniauth.auth']).to be_nil
    end

    it 'rejects a callback without a state' do
      start_sign_in

      get '/omniauth/google_oauth2/callback', params: { code: 'code' }

      expect(response).to redirect_to('http://www.example.com/auth/sign_in')
      expect(a_request(:post, token_url)).not_to have_been_made
    end

    it 'rejects a callback with a state from a different sign in' do
      start_sign_in

      get '/omniauth/google_oauth2/callback', params: { code: 'code', state: 'b' * 48 }

      expect(response).to redirect_to('http://www.example.com/auth/sign_in')
      expect(a_request(:post, token_url)).not_to have_been_made
    end

    it 'exchanges the code when the state matches the sign in' do
      query = start_sign_in

      get '/omniauth/google_oauth2/callback', params: { code: 'code', state: query['state'] }

      expect(a_request(:post, token_url)).to have_been_made.once
    end

    it 'signs in an existing user when Google returns an ID token with the access token' do
      user = create(:user, email: 'google@example.com')
      client_id = 'client.apps.googleusercontent.com'
      configure_client = ->(env) { env['omniauth.strategy'].options.client_id = client_id }
      allow(OmniAuth.config).to receive(:before_callback_phase).and_return(configure_client)

      claims = { iss: 'https://accounts.google.com', aud: client_id, sub: '123', exp: 1.hour.from_now.to_i }
      id_token = JWT.encode(claims, OpenSSL::PKey::RSA.generate(2048), 'RS256')
      profile = { sub: '123', email: user.email, email_verified: true }
      headers = { 'Content-Type' => 'application/json' }
      stub_request(:post, token_url).to_return(body: { access_token: 'access-token', id_token: id_token }.to_json, headers: headers)
      stub_request(:post, 'https://www.googleapis.com/oauth2/v3/tokeninfo').to_return(body: { scope: 'email profile' }.to_json, headers: headers)
      stub_request(:get, 'https://www.googleapis.com/oauth2/v3/userinfo').to_return(body: profile.to_json, headers: headers)
      query = start_sign_in

      get '/omniauth/google_oauth2/callback', params: { code: 'code', state: query['state'] }

      expect(response).to redirect_to('http://www.example.com/auth/google_oauth2/callback')
      expect(session['dta.omniauth.auth'].dig('info', 'email')).to eq(user.email)
      follow_redirect!
      expect(response).to redirect_to(%r{/app/login\?email=.+&sso_auth_token=.+$})
    end
  end
end
