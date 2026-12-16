require 'rails_helper'

RSpec.describe 'TikTok Authorization API', type: :request do
  let(:account) { create(:account) }

  describe 'POST /api/v1/accounts/{account.id}/tiktok/authorization' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/tiktok/authorization"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:agent) { create(:user, account: account, role: :agent) }
      let(:administrator) { create(:user, account: account, role: :administrator) }

      before do
        InstallationConfig.where(name: %w[TIKTOK_APP_ID TIKTOK_APP_SECRET]).delete_all
        GlobalConfig.clear_cache
      end

      it 'returns unauthorized for agent' do
        with_modified_env TIKTOK_APP_ID: 'tiktok-app-id', TIKTOK_APP_SECRET: 'tiktok-app-secret' do
          post "/api/v1/accounts/#{account.id}/tiktok/authorization",
               headers: agent.create_new_auth_token,
               as: :json
        end

        expect(response).to have_http_status(:unauthorized)
      end

      it 'returns unauthorized when TikTok is disabled for the account' do
        account.disable_features!('channel_tiktok')

        with_modified_env TIKTOK_APP_ID: 'tiktok-app-id', TIKTOK_APP_SECRET: 'tiktok-app-secret' do
          post "/api/v1/accounts/#{account.id}/tiktok/authorization",
               headers: administrator.create_new_auth_token,
               as: :json
        end

        expect(response).to have_http_status(:unauthorized)
      end

      it 'creates a new authorization and returns the redirect url' do
        account.enable_features!('channel_tiktok')

        travel_to Time.zone.parse('2025-01-01 00:00:00 UTC') do
          with_modified_env TIKTOK_APP_ID: 'tiktok-app-id', TIKTOK_APP_SECRET: 'tiktok-app-secret' do
            post "/api/v1/accounts/#{account.id}/tiktok/authorization",
                 headers: administrator.create_new_auth_token,
                 as: :json
          end

          expect(response).to have_http_status(:success)
          expect(response.parsed_body['success']).to be true

          state = Rack::Utils.parse_query(URI(response.parsed_body['url']).query).fetch('state')
          expect(response.parsed_body['url']).to eq(Tiktok::AuthClient.authorize_url(state: state))
          expect(JWT.decode(state, 'tiktok-app-secret', true, algorithm: 'HS256').first).to include('sub' => account.id)
          expect(oauth_state_cookie('tiktok')).to eq(state)
        end
      end
    end
  end
end
