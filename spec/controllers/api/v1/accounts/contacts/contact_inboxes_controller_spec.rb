require 'rails_helper'

RSpec.describe '/api/v1/accounts/{account.id}/contacts/:id/contact_inboxes', type: :request do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account, email: 'f.o.o.b.a.r@gmail.com', identifier: 'contact-identifier') }
  let(:channel_twilio_sms) { create(:channel_twilio_sms, account: account) }
  let(:channel_email) { create(:channel_email, account: account) }
  let(:channel_api) { create(:channel_api, account: account) }
  let(:agent) { create(:user, account: account) }

  describe 'GET /api/v1/accounts/{account.id}/contacts/:id/contact_inboxes' do
    context 'when unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/contact_inboxes"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when authenticated user with access to inbox' do
      it 'creates a contact inbox' do
        create(:inbox_member, inbox: channel_api.inbox, user: agent)
        expect do
          post "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/contact_inboxes",
               params: { inbox_id: channel_api.inbox.id },
               headers: agent.create_new_auth_token,
               as: :json
        end.to change(ContactInbox, :count).by(1)

        expect(response).to have_http_status(:success)
        contact_inbox = contact.reload.contact_inboxes.find_by(inbox_id: channel_api.inbox.id)
        expect(contact_inbox).to be_present
        expect(contact_inbox.hmac_verified).to be(false)
      end

      it 'creates a valid email contact inbox' do
        create(:inbox_member, inbox: channel_email.inbox, user: agent)
        expect do
          post "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/contact_inboxes",
               params: { inbox_id: channel_email.inbox.id },
               headers: agent.create_new_auth_token,
               as: :json
        end.to change(ContactInbox, :count).by(1)

        expect(response).to have_http_status(:success)
        expect(contact.reload.contact_inboxes.map(&:inbox_id)).to include(channel_email.inbox.id)
      end

      it 'does not trust client supplied hmac_verified param' do
        create(:inbox_member, inbox: channel_api.inbox, user: agent)
        expect do
          post "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/contact_inboxes",
               params: { inbox_id: channel_api.inbox.id, hmac_verified: true },
               headers: agent.create_new_auth_token,
               as: :json
        end.to change(ContactInbox, :count).by(1)

        expect(response).to have_http_status(:success)
        contact_inbox = contact.reload.contact_inboxes.find_by(inbox_id: channel_api.inbox.id)
        expect(contact_inbox).to be_present
        expect(contact_inbox.hmac_verified).to be(false)
      end

      it 'creates an hmac verified contact inbox with a valid identifier hash' do
        create(:inbox_member, inbox: channel_api.inbox, user: agent)
        identifier_hash = OpenSSL::HMAC.hexdigest('sha256', channel_api.hmac_token, contact.identifier)

        expect do
          post "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/contact_inboxes",
               params: { inbox_id: channel_api.inbox.id, identifier: contact.identifier, identifier_hash: identifier_hash },
               headers: agent.create_new_auth_token,
               as: :json
        end.to change(ContactInbox, :count).by(1)

        expect(response).to have_http_status(:success)
        contact_inbox = contact.reload.contact_inboxes.find_by(inbox_id: channel_api.inbox.id)
        expect(contact_inbox).to be_present
        expect(contact_inbox.hmac_verified).to be(true)
      end

      # Only a signed token proves the identity of a token identified contact.
      it 'creates an unverified contact inbox for a token identified contact with a valid identifier hash' do
        contact.assign_verified_attributes({ identifier: contact.identifier }, source: VerifiableAttributes::SOURCE_JWT)
        contact.save!
        create(:inbox_member, inbox: channel_api.inbox, user: agent)
        identifier_hash = OpenSSL::HMAC.hexdigest('sha256', channel_api.hmac_token, contact.identifier)

        expect do
          post "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/contact_inboxes",
               params: { inbox_id: channel_api.inbox.id, identifier: contact.identifier, identifier_hash: identifier_hash },
               headers: agent.create_new_auth_token,
               as: :json
        end.to change(ContactInbox, :count).by(1)

        expect(response).to have_http_status(:success)
        expect(contact.reload.contact_inboxes.find_by(inbox_id: channel_api.inbox.id).hmac_verified).to be(false)
      end

      # Each value keeps its own mark. The email mark still counts after the identifier changed.
      it 'creates an unverified contact inbox for a contact whose identifier changed but whose email is verified' do
        contact.assign_verified_attributes({ identifier: contact.identifier, email: contact.email }, source: VerifiableAttributes::SOURCE_JWT)
        contact.save!
        contact.update!(identifier: 'crm-9981')
        create(:inbox_member, inbox: channel_api.inbox, user: agent)
        identifier_hash = OpenSSL::HMAC.hexdigest('sha256', channel_api.hmac_token, 'crm-9981')

        expect do
          post "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/contact_inboxes",
               params: { inbox_id: channel_api.inbox.id, identifier: 'crm-9981', identifier_hash: identifier_hash },
               headers: agent.create_new_auth_token,
               as: :json
        end.to change(ContactInbox, :count).by(1)

        expect(response).to have_http_status(:success)
        expect(contact.reload.contact_inboxes.find_by(inbox_id: channel_api.inbox.id).hmac_verified).to be(false)
      end

      it 'does not mark the contact inbox hmac verified with an invalid identifier hash' do
        create(:inbox_member, inbox: channel_api.inbox, user: agent)
        identifier_hash = OpenSSL::HMAC.hexdigest('sha256', 'wrong-token', contact.identifier)

        post "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/contact_inboxes",
             params: { inbox_id: channel_api.inbox.id, identifier: contact.identifier, identifier_hash: identifier_hash },
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(contact.reload.contact_inboxes.find_by(inbox_id: channel_api.inbox.id).hmac_verified).to be(false)
      end

      it 'does not mark the contact inbox hmac verified when the identifier is missing' do
        create(:inbox_member, inbox: channel_api.inbox, user: agent)
        identifier_hash = OpenSSL::HMAC.hexdigest('sha256', channel_api.hmac_token, contact.identifier)

        post "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/contact_inboxes",
             params: { inbox_id: channel_api.inbox.id, identifier_hash: identifier_hash },
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(contact.reload.contact_inboxes.find_by(inbox_id: channel_api.inbox.id).hmac_verified).to be(false)
      end

      it 'does not mark the contact inbox hmac verified when the identifier belongs to another contact' do
        create(:inbox_member, inbox: channel_api.inbox, user: agent)
        identifier_hash = OpenSSL::HMAC.hexdigest('sha256', channel_api.hmac_token, 'other-identifier')

        post "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/contact_inboxes",
             params: { inbox_id: channel_api.inbox.id, identifier: 'other-identifier', identifier_hash: identifier_hash },
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(contact.reload.contact_inboxes.find_by(inbox_id: channel_api.inbox.id).hmac_verified).to be(false)
      end

      it 'throws error for invalid source id' do
        create(:inbox_member, inbox: channel_twilio_sms.inbox, user: agent)
        expect do
          post "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/contact_inboxes",
               params: { inbox_id: channel_twilio_sms.inbox.id },
               headers: agent.create_new_auth_token,
               as: :json
        end.not_to change(ContactInbox, :count)

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end
end
