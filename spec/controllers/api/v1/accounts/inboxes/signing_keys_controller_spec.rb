require 'rails_helper'

RSpec.describe 'Inbox signing keys API', type: :request do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:signing_keys_url) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/signing_keys" }

  before { account.enable_features!('signed_identity') }

  describe 'GET /api/v1/accounts/{account_id}/inboxes/{inbox_id}/signing_keys' do
    let!(:signing_key) { create(:contact_identity_signing_key, inbox: inbox) }

    it 'lists the keys of the inbox without their secrets' do
      create(:contact_identity_signing_key, inbox: create(:inbox, account: account))

      get signing_keys_url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['payload']).to contain_exactly(
        'id' => signing_key.id, 'secret_suffix' => signing_key.secret.last(4), 'created_at' => signing_key.created_at.to_i
      )
    end

    it 'returns how many keys an inbox can have' do
      get signing_keys_url, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['meta']).to eq('max_keys' => ContactIdentity::SigningKey::MAX_KEYS_PER_INBOX)
    end

    it 'rejects an agent' do
      get signing_keys_url, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'rejects a request without a user' do
      get signing_keys_url, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'rejects an account without the feature' do
      account.disable_features!('signed_identity')

      get signing_keys_url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'does not find an inbox of another account' do
      other_inbox = create(:inbox)

      get "/api/v1/accounts/#{account.id}/inboxes/#{other_inbox.id}/signing_keys", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST /api/v1/accounts/{account_id}/inboxes/{inbox_id}/signing_keys' do
    it 'creates a key and returns its secret once' do
      post signing_keys_url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      signing_key = inbox.contact_identity_signing_keys.sole
      expect(response.parsed_body).to include('id' => signing_key.id, 'secret' => signing_key.secret)
    end

    it 'does not create a third key' do
      create_list(:contact_identity_signing_key, 2, inbox: inbox)

      post signing_keys_url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq 'An inbox can have at most 2 signing keys'
      expect(inbox.contact_identity_signing_keys.count).to eq 2
    end

    it 'does not create a key on an inbox that cannot receive a signed token' do
      email_inbox = create(:inbox, :with_email, account: account)

      post "/api/v1/accounts/#{account.id}/inboxes/#{email_inbox.id}/signing_keys", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(email_inbox.contact_identity_signing_keys).to be_empty
    end

    it 'rejects an agent' do
      post signing_keys_url, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(inbox.contact_identity_signing_keys).to be_empty
    end

    it 'rejects an account without the feature' do
      account.disable_features!('signed_identity')

      post signing_keys_url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(inbox.contact_identity_signing_keys).to be_empty
    end
  end

  describe 'DELETE /api/v1/accounts/{account_id}/inboxes/{inbox_id}/signing_keys/{id}' do
    let!(:signing_key) { create(:contact_identity_signing_key, inbox: inbox) }

    it 'deletes the key' do
      delete "#{signing_keys_url}/#{signing_key.id}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(inbox.contact_identity_signing_keys).to be_empty
    end

    it 'does not delete a key of another inbox' do
      other_key = create(:contact_identity_signing_key, inbox: create(:inbox, account: account))

      delete "#{signing_keys_url}/#{other_key.id}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
      expect(other_key.reload).to be_present
    end

    it 'rejects an agent' do
      delete "#{signing_keys_url}/#{signing_key.id}", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(signing_key.reload).to be_present
    end
  end
end
