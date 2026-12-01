require 'rails_helper'

RSpec.describe 'Public Inbox Contacts API', type: :request do
  let!(:api_channel) { create(:channel_api) }
  let!(:contact) { create(:contact, account: api_channel.account, identifier: 'existing-identifier') }
  let!(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: api_channel.inbox) }

  describe 'POST /public/api/v1/inboxes/{identifier}/contact' do
    it 'creates a contact and return the source id' do
      post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts"

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data.keys).to include('email', 'id', 'name', 'phone_number', 'pubsub_token', 'source_id')
      expect(data['source_id']).not_to be_nil
      expect(data['pubsub_token']).not_to be_nil
    end

    it 'persists the identifier of the contact' do
      identifier = 'contact-identifier'
      post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts", params: { identifier: identifier }

      expect(response).to have_http_status(:success)
      db_contact = api_channel.account.contacts.find_by(identifier: identifier)
      expect(db_contact).not_to be_nil
    end

    context 'when the inbox requires HMAC' do
      before { api_channel.update!(hmac_mandatory: true) }

      it 'rejects a contact without an identifier hash' do
        expect do
          post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts", params: { identifier: 'contact-identifier' }
        end.not_to change(Contact, :count)

        expect(response).to have_http_status(:unauthorized)
      end

      it 'creates a contact with the identifier hash of the provided identifier' do
        identifier_hash = OpenSSL::HMAC.hexdigest('sha256', api_channel.hmac_token, 'contact-identifier')

        post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts",
             params: { identifier: 'contact-identifier', identifier_hash: identifier_hash }

        expect(response).to have_http_status(:success)
        expect(api_channel.account.contacts.find_by(identifier: 'contact-identifier')).not_to be_nil
      end
    end

    context 'with an existing source id' do
      let(:contact_hash) { OpenSSL::HMAC.hexdigest('sha256', api_channel.hmac_token, contact.identifier) }
      let(:other_hash) { OpenSSL::HMAC.hexdigest('sha256', api_channel.hmac_token, 'other-identifier') }

      it 'returns the existing contact inbox without a hash when identity validation is not mandatory' do
        post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts", params: { source_id: contact_inbox.source_id }

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['source_id']).to eq(contact_inbox.source_id)
      end

      it 'rejects a hash for a different identifier' do
        post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts",
             params: { source_id: contact_inbox.source_id, identifier: 'other-identifier', identifier_hash: other_hash }

        expect(response).to have_http_status(:unauthorized)
        expect(response.parsed_body).not_to have_key('pubsub_token')
        expect(contact_inbox.reload.hmac_verified).to be(false)
      end

      it 'returns and verifies the existing contact inbox with a hash for its contact' do
        post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts",
             params: { source_id: contact_inbox.source_id, identifier: contact.identifier, identifier_hash: contact_hash }

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['source_id']).to eq(contact_inbox.source_id)
        expect(contact_inbox.reload.hmac_verified).to be(true)
      end

      context 'when identity validation is mandatory' do
        before { api_channel.update!(hmac_mandatory: true) }

        it 'rejects a request without a hash' do
          post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts", params: { source_id: contact_inbox.source_id }

          expect(response).to have_http_status(:unauthorized)
          expect(response.parsed_body).not_to have_key('pubsub_token')
          expect(response.parsed_body).not_to have_key('source_id')
        end

        it 'rejects a hash for a different identifier' do
          post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts",
               params: { source_id: contact_inbox.source_id, identifier: 'other-identifier', identifier_hash: other_hash }

          expect(response).to have_http_status(:unauthorized)
          expect(response.parsed_body).not_to have_key('pubsub_token')
          expect(contact_inbox.reload.hmac_verified).to be(false)
        end

        it 'returns the existing contact inbox with a hash for its contact' do
          post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts",
               params: { source_id: contact_inbox.source_id, identifier: contact.identifier, identifier_hash: contact_hash }

          expect(response).to have_http_status(:success)
          expect(response.parsed_body['source_id']).to eq(contact_inbox.source_id)
        end

        it 'returns the same contact inbox when the same create is sent twice for a contact without an identifier' do
          email_contact = create(:contact, account: api_channel.account, email: 'repeat@example.com', identifier: nil)
          params = { source_id: 'repeat-source-id', identifier: 'other-identifier', identifier_hash: other_hash, email: email_contact.email }

          2.times do
            post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts", params: params

            expect(response).to have_http_status(:success)
            expect(response.parsed_body['source_id']).to eq('repeat-source-id')
          end
          expect(email_contact.contact_inboxes.find_by(source_id: 'repeat-source-id').hmac_verified).to be(false)
        end

        it 'creates a new contact inbox for an unknown source id with a hash for the submitted identifier' do
          post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts",
               params: { source_id: 'new-source-id', identifier: 'other-identifier', identifier_hash: other_hash }

          expect(response).to have_http_status(:success)
          expect(response.parsed_body['source_id']).to eq('new-source-id')
        end
      end
    end
  end

  describe 'GET /public/api/v1/inboxes/{identifier}/contact/{source_id}' do
    it 'gets a contact when present' do
      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}"

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data.keys).to include('email', 'id', 'name', 'phone_number', 'pubsub_token', 'source_id')
      expect(data['source_id']).to eq contact_inbox.source_id
      expect(data['pubsub_token']).to eq contact_inbox.pubsub_token
    end

    it 'marks the contact inbox verified when the identifier hash matches the selected contact' do
      identifier_hash = OpenSSL::HMAC.hexdigest('sha256', api_channel.hmac_token, contact.identifier)

      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}",
          params: { identifier: contact.identifier, identifier_hash: identifier_hash }

      expect(response).to have_http_status(:success)
      expect(contact_inbox.reload.hmac_verified).to be(true)
    end

    it 'does not verify a contact inbox with a hash for a different identifier' do
      other_hash = OpenSSL::HMAC.hexdigest('sha256', api_channel.hmac_token, 'other-identifier')

      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}",
          params: { identifier: 'other-identifier', identifier_hash: other_hash }

      expect(response).to have_http_status(:unauthorized)
      expect(contact_inbox.reload.hmac_verified).to be(false)
    end

    it 'does not verify a contact inbox whose contact has no identifier' do
      contact.update!(identifier: nil)
      other_hash = OpenSSL::HMAC.hexdigest('sha256', api_channel.hmac_token, 'other-identifier')

      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}",
          params: { identifier: 'other-identifier', identifier_hash: other_hash }

      expect(response).to have_http_status(:unauthorized)
      expect(contact_inbox.reload.hmac_verified).to be(false)
    end
  end

  describe 'PATCH /public/api/v1/inboxes/{identifier}/contact/{source_id}' do
    it 'updates a contact when present' do
      patch "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}",
            params: { name: 'John Smith' }

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data['name']).to eq 'John Smith'
    end

    it 'does not expose internal contact columns' do
      contact.update!(identifier: 'contact-identifier', custom_attributes: { tier: 'vip' }, additional_attributes: { company_name: 'Acme' })

      patch "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}",
            params: { name: 'John Smith' }

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data.keys).to include('email', 'id', 'name', 'phone_number', 'pubsub_token', 'source_id')
      expect(data.keys).not_to include('account_id', 'identifier', 'custom_attributes', 'additional_attributes', 'company_id')
    end

    it 'does not update a contact with a hash for a different identifier' do
      other_hash = OpenSSL::HMAC.hexdigest('sha256', api_channel.hmac_token, 'other-identifier')

      patch "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}",
            params: { name: 'John Smith', identifier: 'other-identifier', identifier_hash: other_hash }

      expect(response).to have_http_status(:unauthorized)
      expect(contact.reload.name).not_to eq 'John Smith'
      expect(contact_inbox.reload.hmac_verified).to be(false)
    end

    it 'does not merge an anonymous session into an identified contact with the same email' do
      anonymous_contact = create(:contact, account: api_channel.account)
      anonymous_session = create(:contact_inbox, contact: anonymous_contact, inbox: api_channel.inbox)
      create(:contact, account: api_channel.account, identifier: 'customer-1', email: 'customer@test.com', name: 'Customer',
                       phone_number: '+919999888877')

      patch "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{anonymous_session.source_id}",
            params: { email: 'customer@test.com' }

      expect(response).to have_http_status(:success)
      expect(response.parsed_body).to include('id' => anonymous_contact.id, 'name' => anonymous_contact.name, 'phone_number' => nil)
      expect(anonymous_session.reload.contact_id).to eq anonymous_contact.id
    end
  end
end
