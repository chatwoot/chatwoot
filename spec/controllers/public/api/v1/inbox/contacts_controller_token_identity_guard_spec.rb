require 'rails_helper'

# Legacy input never reaches a contact that has a verified value on the client API.
# Only a signed token proves that identity.
RSpec.describe 'Public Inbox Contacts API with contacts that have verified values', type: :request do
  let(:api_channel) { create(:channel_api) }
  let(:account) { api_channel.account }
  let(:inbox) { api_channel.inbox }
  let(:token_contact) do
    create(:contact, account: account, name: 'Customer', identifier: 'customer-1', email: 'customer@example.com', phone_number: '+919999888877')
  end
  let(:token_session) { create(:contact_inbox, contact: token_contact, inbox: inbox, hmac_verified: true) }
  let(:token_conversation) { create(:conversation, account: account, inbox: inbox, contact: token_contact, contact_inbox: token_session) }

  before do
    token_contact.assign_verified_attributes(
      { identifier: 'customer-1', email: 'customer@example.com', phone_number: '+919999888877' },
      source: VerifiableAttributes::SOURCE_JWT
    )
    token_contact.save!
    token_conversation
  end

  def create_contact(params)
    post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts", params: params
  end

  def hash_for(identifier)
    OpenSSL::HMAC.hexdigest('sha256', api_channel.hmac_token, identifier)
  end

  def created_contact
    Contact.find(response.parsed_body['id'])
  end

  describe 'POST /public/api/v1/inboxes/{identifier}/contacts' do
    shared_examples 'a request that creates a separate contact' do
      it 'creates a separate contact without the value and does not return the details of the token identified contact' do
        expect { create_contact(params) }.to change(account.contacts, :count).by(1)

        expect(response).to have_http_status(:success)
        expect(response.parsed_body).not_to include('id' => token_contact.id)
        expect(response.parsed_body.values_at('name', 'email', 'phone_number')).not_to include('Customer', 'customer@example.com', '+919999888877')
        expect(created_contact).to have_attributes(identifier: nil, email: nil, phone_number: nil)
        expect(token_contact.reload.contact_inboxes).to contain_exactly(token_session)
      end
    end

    context 'when the request names the identifier of the token identified contact' do
      let(:params) { { identifier: 'customer-1' } }

      it_behaves_like 'a request that creates a separate contact'
    end

    context 'when the request names the email of the token identified contact' do
      let(:params) { { email: 'Customer@Example.com' } }

      it_behaves_like 'a request that creates a separate contact'
    end

    context 'when the request names the phone number of the token identified contact' do
      let(:params) { { phone_number: '+919999888877' } }

      it_behaves_like 'a request that creates a separate contact'
    end

    context 'when the inbox requires identity validation and the request has a valid hash for the identifier' do
      let(:params) { { identifier: 'customer-1', identifier_hash: hash_for('customer-1') } }

      before { api_channel.update!(hmac_mandatory: true) }

      it_behaves_like 'a request that creates a separate contact'
    end

    # An agent or an integration changed the identifier after a token verified it. The email and phone marks still count.
    [nil, 'crm-9981'].each do |current_identifier|
      context "when the identifier of the token identified contact changed to #{current_identifier.inspect}" do
        before { token_contact.update!(identifier: current_identifier) }

        context 'when the request names the email of the contact' do
          let(:params) { { email: 'customer@example.com' } }

          it_behaves_like 'a request that creates a separate contact'
        end

        context 'when the request names the phone number of the contact' do
          let(:params) { { phone_number: '+919999888877' } }

          it_behaves_like 'a request that creates a separate contact'
        end
      end
    end

    context 'when the request names the changed identifier of the token identified contact' do
      let(:params) { { identifier: 'crm-9981' } }

      before { token_contact.update!(identifier: 'crm-9981') }

      it_behaves_like 'a request that creates a separate contact'
    end

    it 'keeps the other values for the new contact' do
      create_contact(identifier: 'new-user', email: 'customer@example.com', name: 'New user')

      expect(response).to have_http_status(:success)
      expect(created_contact).to have_attributes(identifier: 'new-user', email: nil, name: 'New user')
      expect(token_contact.reload.contact_inboxes).to contain_exactly(token_session)
    end

    it 'attaches to a contact without verified values that holds another value of the request' do
      plain_contact = create(:contact, account: account, email: 'plain@example.com')

      expect { create_contact(identifier: 'customer-1', email: 'plain@example.com') }.not_to change(account.contacts, :count)

      expect(response).to have_http_status(:success)
      expect(response.parsed_body).to include('id' => plain_contact.id, 'email' => 'plain@example.com')
      expect(plain_contact.reload.identifier).to be_nil
      expect(plain_contact.contact_inboxes.pluck(:source_id)).to contain_exactly(response.parsed_body['source_id'])
      expect(token_contact.reload.contact_inboxes).to contain_exactly(token_session)
    end

    context 'when contacts without verified values hold the values' do
      it 'attaches to the contact that holds the identifier' do
        plain_contact = create(:contact, account: account, identifier: 'plain-user', email: 'plain@example.com')

        create_contact(identifier: 'plain-user')

        expect(response).to have_http_status(:success)
        expect(response.parsed_body).to include('id' => plain_contact.id, 'email' => 'plain@example.com')
      end

      it 'attaches to the contact that holds the email' do
        plain_contact = create(:contact, account: account, email: 'plain@example.com')

        create_contact(email: 'Plain@Example.com')

        expect(response).to have_http_status(:success)
        expect(response.parsed_body).to include('id' => plain_contact.id)
      end

      it 'attaches to the contact that holds the phone number' do
        plain_contact = create(:contact, account: account, phone_number: '+919999000011')

        create_contact(phone_number: '+919999000011')

        expect(response).to have_http_status(:success)
        expect(response.parsed_body).to include('id' => plain_contact.id)
      end
    end

    # The controller repeats the lookups of ContactInboxWithContactBuilder.
    # If the builder stops matching one of these values, the first expectation fails and the guard needs the same change.
    describe 'lookups shared with the builder' do
      {
        identifier: { identifier: 'customer-1' },
        email: { email: 'CUSTOMER@example.com' },
        phone_number: { phone_number: '+919999888877' }
      }.each do |attribute, values|
        it "leaves out the #{attribute} that the builder matches to the token identified contact" do
          builder_session = ContactInboxWithContactBuilder.new(inbox: inbox, contact_attributes: values, source_id: SecureRandom.uuid).perform
          expect(builder_session.contact).to eq(token_contact)

          expect { create_contact(values) }.not_to change(token_contact.contact_inboxes, :count)
          expect(response.parsed_body['id']).not_to eq(token_contact.id)
        end
      end

      # The builder also matches phone number candidates. The guard does not check them because this endpoint does not accept them.
      it 'does not pass phone number candidates to the builder' do
        expect { create_contact(phone_number_candidates: ['+919999888877']) }.not_to change(token_contact.contact_inboxes, :count)
        expect(response.parsed_body['id']).not_to eq(token_contact.id)
      end
    end
  end

  describe 'a valid hash on a session of the token identified contact' do
    let(:session) { create(:contact_inbox, contact: token_contact, inbox: inbox) }
    let(:valid_hash_params) { { identifier: 'customer-1', identifier_hash: hash_for('customer-1') } }

    def conversation_ids(session)
      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{session.source_id}/conversations"
      response.parsed_body.pluck('id')
    end

    it 'does not verify the session on show' do
      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{session.source_id}", params: valid_hash_params

      expect(response).to have_http_status(:success)
      expect(response.parsed_body).to include('id' => token_contact.id, 'source_id' => session.source_id, 'email' => 'customer@example.com')
      expect(session.reload.hmac_verified).to be(false)
      expect(conversation_ids(session)).to be_empty
    end

    it 'does not verify the session on update' do
      patch "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{session.source_id}", params: valid_hash_params

      expect(response).to have_http_status(:success)
      expect(response.parsed_body).to include('id' => token_contact.id, 'source_id' => session.source_id)
      expect(session.reload.hmac_verified).to be(false)
      expect(conversation_ids(session)).to be_empty
    end

    it 'keeps a session that is already verified verified' do
      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{token_session.source_id}", params: valid_hash_params

      expect(response).to have_http_status(:success)
      expect(token_session.reload.hmac_verified).to be(true)
      expect(conversation_ids(token_session)).to contain_exactly(token_conversation.display_id)
    end

    it 'does not verify the session when the identifier of the contact changed and its email is still verified' do
      token_contact.update!(identifier: 'crm-9981')

      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{session.source_id}",
          params: { identifier: 'crm-9981', identifier_hash: hash_for('crm-9981') }

      expect(response).to have_http_status(:success)
      expect(session.reload.hmac_verified).to be(false)
      expect(conversation_ids(session)).to be_empty
    end

    it 'still refuses a wrong hash' do
      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{token_session.source_id}",
          params: { identifier: 'customer-1', identifier_hash: 'wrong' }

      expect(response).to have_http_status(:unauthorized)
      expect(token_session.reload.hmac_verified).to be(true)
    end
  end

  describe 'PATCH /public/api/v1/inboxes/{identifier}/contacts/{source_id} without a hash' do
    it 'does not change the verified values of the token identified contact from its own session' do
      session = create(:contact_inbox, contact: token_contact, inbox: inbox)

      patch "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{session.source_id}",
            params: { identifier: 'other-user', email: 'other@example.com', phone_number: '+919999000011', name: 'Changed' }

      expect(response).to have_http_status(:success)
      expect(token_contact.reload).to have_attributes(identifier: 'customer-1', email: 'customer@example.com', phone_number: '+919999888877',
                                                      name: 'Changed')
    end
  end
end
