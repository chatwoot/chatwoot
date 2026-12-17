require 'rails_helper'

RSpec.describe '/api/v1/widget/config', type: :request do
  let(:account) { create(:account) }
  let(:web_widget) { create(:channel_widget, account: account) }
  let!(:contact) { create(:contact, account: account) }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: web_widget.inbox) }
  let(:payload) { { source_id: contact_inbox.source_id, inbox_id: web_widget.inbox.id } }
  let(:token) { Widget::TokenService.new(payload: payload).generate_token }

  describe 'POST /api/v1/widget/config' do
    let(:params) { { website_token: web_widget.website_token } }
    let(:response_keys) { %w[website_channel_config contact global_config] }

    context 'with invalid website token' do
      it 'returns not found' do
        post '/api/v1/widget/config', params: { website_token: '' }
        expect(response).to have_http_status(:not_found)
      end
    end

    context 'with correct website token and missing X-Auth-Token' do
      it 'returns widget config along with a new contact' do
        expect do
          post '/api/v1/widget/config',
               params: params,
               as: :json
        end.to change(Contact, :count).by(1)

        expect(response).to have_http_status(:success)
        response_data = response.parsed_body
        expect(response_data.keys).to include(*response_keys)
      end
    end

    context 'with a help center linked to the inbox' do
      it 'returns only the portal fields the widget needs' do
        portal = create(:portal, account: account, slug: 'docs', config: { allowed_locales: %w[en es] })
        web_widget.inbox.update!(portal: portal)

        post '/api/v1/widget/config', params: params, as: :json

        expect(response.parsed_body['website_channel_config']['portal']).to eq(
          'slug' => 'docs', 'config' => { 'allowed_locales' => %w[en es] }
        )
      end
    end

    context 'with correct website token and valid X-Auth-Token' do
      it 'returns widget config along with the same contact' do
        expect do
          post '/api/v1/widget/config',
               params: params,
               headers: { 'X-Auth-Token' => token },
               as: :json
        end.not_to change(Contact, :count)

        expect(response).to have_http_status(:success)
        response_data = response.parsed_body
        expect(response_data.keys).to include(*response_keys)
        expect(response_data['contact']['pubsub_token']).to eq(contact_inbox.pubsub_token)
      end

      it 'returns only presence flags for the contact details' do
        contact.update!(name: 'Jane', email: 'jane@example.com', phone_number: '+15555550100', identifier: 'jane-id')

        post '/api/v1/widget/config',
             params: params,
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response.parsed_body['contact']).to eq(
          'id' => contact.id,
          'has_email' => true,
          'has_name' => true,
          'has_phone_number' => true,
          'pubsub_token' => contact_inbox.pubsub_token
        )
      end

      it 'returns 401 if account is suspended' do
        account.update!(status: :suspended)

        post '/api/v1/widget/config',
             params: params,
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'returns only the portal fields the widget reads' do
        portal = create(:portal, account: account, custom_domain: 'help.example.com',
                                 config: { allowed_locales: ['en'], draft_locales: ['fr'] })
        web_widget.inbox.update!(portal: portal)

        post '/api/v1/widget/config',
             params: params,
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response.parsed_body['website_channel_config']['portal']).to eq(
          'slug' => portal.slug,
          'config' => { 'allowed_locales' => ['en'] }
        )
      end
    end

    context 'with correct website token and invalid X-Auth-Token' do
      it 'returns widget config and new contact with error message' do
        expect do
          post '/api/v1/widget/config',
               params: params,
               headers: { 'X-Auth-Token' => 'invalid token' },
               as: :json
        end.to change(Contact, :count).by(1)

        expect(response).to have_http_status(:success)
        response_data = response.parsed_body
        expect(response_data.keys).to include(*response_keys)
      end
    end
  end
end
