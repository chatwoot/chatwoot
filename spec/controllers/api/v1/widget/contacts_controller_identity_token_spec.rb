require 'rails_helper'

# Only POST /api/v1/widget/contact/identify reads a signed token.
# The legacy set_user endpoint and the public API ignore a valid token.
RSpec.describe 'Requests that carry a signed identity token', type: :request do
  let(:account) { create(:account) }
  let(:claims) { { identifier: 'user-123', name: 'Priya', email: 'priya@example.com' } }

  # The token would verify on the identify endpoint, so these requests show that the other endpoints ignore it.
  before { account.enable_features!(ContactIdentity::SigningKey::FEATURE) }

  def token_for(inbox)
    JWT.encode(claims, inbox.contact_identity_signing_keys.create!.secret, 'HS256')
  end

  describe 'PATCH /api/v1/widget/contact/set_user' do
    let(:contact_inbox) { create(:contact_inbox, inbox: web_widget.inbox, contact: create(:contact, account: account)) }
    let(:headers) do
      { 'X-Auth-Token' => Widget::TokenService.new(payload: { source_id: contact_inbox.source_id, inbox_id: web_widget.inbox.id }).generate_token }
    end
    let(:params) { { website_token: web_widget.website_token, identifier: 'user-123', identity_token: token_for(web_widget.inbox) } }

    context 'when the inbox does not require identity' do
      let(:web_widget) { create(:channel_widget, account: account) }

      it 'identifies the contact as a request without a hash does, and does not verify the session' do
        patch '/api/v1/widget/contact/set_user', params: params, headers: headers, as: :json

        expect(response).to have_http_status(:success)
        expect(contact_inbox.reload.hmac_verified).to be(false)
        expect(contact_inbox.contact.identifier).to eq 'user-123'
      end
    end

    context 'when the inbox requires identity' do
      let(:web_widget) { create(:channel_widget, account: account, hmac_mandatory: true) }

      it 'rejects the request as it rejects one without a hash' do
        patch '/api/v1/widget/contact/set_user', params: params, headers: headers, as: :json

        expect(response).to have_http_status(:unauthorized)
        expect(contact_inbox.reload).to have_attributes(hmac_verified: false)
        expect(contact_inbox.contact.identifier).to be_nil
      end
    end
  end

  describe 'POST /public/api/v1/inboxes/{identifier}/contacts' do
    let(:api_channel) { create(:channel_api, account: account, hmac_mandatory: true) }

    it 'rejects the request on an inbox that requires identity' do
      post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts",
           params: { identifier: 'user-123', identity_token: token_for(api_channel.inbox) }

      expect(response).to have_http_status(:unauthorized)
      expect(account.contacts.where(identifier: 'user-123')).to be_empty
    end
  end
end
