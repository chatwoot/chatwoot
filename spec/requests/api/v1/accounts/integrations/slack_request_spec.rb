require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Integrations::Slacks' do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let!(:hook) { create(:integrations_hook, account: account) }

  describe 'POST /api/v1/accounts/{account.id}/integrations/slack' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/integrations/slack", params: {}
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when an administrator connects Slack' do
      let(:path) { "/api/v1/accounts/#{account.id}/integrations/slack" }
      let(:headers) { admin.create_new_auth_token }

      before do
        allow(GlobalConfigService).to receive(:load).and_call_original
        allow(GlobalConfigService).to receive(:load).with('SLACK_CLIENT_ID', nil).and_return('slack-client')
        allow(GlobalConfigService).to receive(:load).with('SLACK_CLIENT_SECRET', nil).and_return('slack-secret')
      end

      it 'requests exactly the supported bot scopes and no user scopes' do
        post "#{path}/auth", headers: headers, as: :json

        expect(response).to have_http_status(:success)
        uri = URI(response.parsed_body.fetch('url'))
        query = URI.decode_www_form(uri.query).to_h
        expect(query.fetch('scope').split(',')).to contain_exactly(
          'channels:history', 'channels:join', 'channels:read', 'chat:write', 'chat:write.customize',
          'files:read', 'files:write', 'groups:history', 'groups:read', 'users:read', 'users:read.email'
        )
        expect(query).not_to have_key('user_scope')
      end

      it 'exchanges the code once using the state issued by the authorization endpoint' do
        with_modified_env FRONTEND_URL: 'https://local.example.com' do
          post "#{path}/auth", headers: headers, as: :json
        end
        expect(response).to have_http_status(:success)
        uri = URI(response.parsed_body.fetch('url'))
        query = URI.decode_www_form(uri.query).to_h
        expect(uri.host).to eq('slack.com')
        expect(query).to include('client_id' => 'slack-client', 'scope' => include('chat:write'),
                                 'redirect_uri' => "https://local.example.com/app/accounts/#{account.id}/settings/integrations/slack")
        state = query.fetch('state')

        hook_builder = instance_double(Integrations::Slack::HookBuilder, perform: hook)
        expect(Integrations::Slack::HookBuilder).to receive(:new).once.and_return(hook_builder)
        post path, params: { code: 'slack-code', state: state }, headers: headers, as: :json
        expect(response).to have_http_status(:success)
        expect(response.parsed_body['id']).to eq('slack')

        post path, params: { code: 'slack-code', state: state }, headers: headers, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
      end

      it 'rejects missing and unissued state before exchanging the code' do
        expect(Integrations::Slack::HookBuilder).not_to receive(:new)
        [nil, SecureRandom.hex(32)].each do |state|
          post path, params: { code: 'slack-code', state: state }, headers: headers, as: :json
          expect(response).to have_http_status(:unprocessable_entity)
        end
      end

      it 'rejects state for a different administrator or account' do
        other_admin = create(:user, account: account, role: :administrator)
        other_account = create(:account)
        create(:account_user, user: admin, account: other_account, role: :administrator)
        post "#{path}/auth", headers: headers, as: :json
        state = URI.decode_www_form(URI(response.parsed_body.fetch('url')).query).to_h.fetch('state')

        expect(Integrations::Slack::HookBuilder).not_to receive(:new)
        post path, params: { code: 'slack-code', state: state }, headers: other_admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:unprocessable_entity)

        post "/api/v1/accounts/#{other_account.id}/integrations/slack", params: { code: 'slack-code', state: state }, headers: headers, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
      end

      it 'forbids an agent from starting authorization' do
        agent = create(:user, account: account, role: :agent)
        post "#{path}/auth", headers: agent.create_new_auth_token, as: :json
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe 'PUT /api/v1/accounts/{account.id}/integrations/slack/' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        put "/api/v1/accounts/#{account.id}/integrations/slack/", params: {}
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'updates hook if the channel id is correct' do
        channel_builder = double
        expect(channel_builder).to receive(:update).and_return(hook)
        expect(Integrations::Slack::ChannelBuilder).to receive(:new).and_return(channel_builder)

        put "/api/v1/accounts/#{account.id}/integrations/slack",
            params: { channel: SecureRandom.hex },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['hooks'][0]['id']).to eql(hook.id)
      end

      it 'does not update the hook if the channel id is not correct' do
        channel_builder = double
        expect(channel_builder).to receive(:update)
        expect(Integrations::Slack::ChannelBuilder).to receive(:new).and_return(channel_builder)

        put "/api/v1/accounts/#{account.id}/integrations/slack",
            params: { channel: SecureRandom.hex },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:unprocessable_entity)
        json_response = response.parsed_body
        expect(json_response['error']).to eql('Invalid slack channel. Please try again')
      end
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/integrations/slack/list_all_channels' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/integrations/slack/list_all_channels", params: {}
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'updates hook if the channel id is correct' do
        channel_builder = double
        expect(channel_builder).to receive(:fetch_channels).and_return([{ 'id' => '1', 'name' => 'channel-1', 'is_private' => true }])
        expect(Integrations::Slack::ChannelBuilder).to receive(:new).and_return(channel_builder)

        get "/api/v1/accounts/#{account.id}/integrations/slack/list_all_channels",
            params: { channel: SecureRandom.hex },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response).to eql([{ 'id' => '1', 'name' => 'channel-1', 'is_private' => true }])
      end
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/integrations/slack' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        delete "/api/v1/accounts/#{account.id}/integrations/slack", params: {}
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'deletes hook' do
        delete "/api/v1/accounts/#{account.id}/integrations/slack",
               headers: admin.create_new_auth_token
        expect(response).to have_http_status(:success)
        expect(Integrations::Hook.find_by(id: hook.id)).to be_nil
      end
    end
  end
end
