require 'rails_helper'

RSpec.describe 'POST /public/api/v1/inboxes/{identifier}/contacts/identify', type: :request do
  let(:api_channel) { create(:channel_api) }
  let(:account) { api_channel.account }
  let(:inbox) { api_channel.inbox }
  let!(:signing_key) { create(:contact_identity_signing_key, inbox: inbox) }
  let(:claims) { { identifier: 'user-1', name: 'Priya', email: 'priya@example.com', phone_number: '+919999888877' } }

  before { account.enable_features!(ContactIdentity::SigningKey::FEATURE) }

  def identity_token(claims, secret: signing_key.secret)
    JWT.encode(claims, secret, 'HS256')
  end

  def identify(inbox_identifier: api_channel.identifier, **params)
    post "/public/api/v1/inboxes/#{inbox_identifier}/contacts/identify", params: params, as: :json
  end

  def verified_attribute_names(contact)
    Contact::VERIFIABLE_ATTRIBUTES.select { |attribute| contact.attribute_verified?(attribute) }
  end

  def response_session
    inbox.contact_inboxes.find_by!(source_id: response.parsed_body['source_id'])
  end

  context 'without a source id' do
    it 'creates a session and a contact, and verifies both' do
      expect { identify(identity_token: identity_token(claims)) }.to change(account.contacts, :count).by(1)

      expect(response).to have_http_status(:success)
      body = response.parsed_body
      session = response_session
      expect(body).to include('source_id' => session.source_id, 'pubsub_token' => session.pubsub_token, 'id' => session.contact_id)
      expect(body).to include('name' => 'Priya', 'email' => 'priya@example.com', 'phone_number' => '+919999888877')
      expect(session.hmac_verified).to be(true)
      expect(verified_attribute_names(session.contact)).to contain_exactly('identifier', 'name', 'email', 'phone_number')
    end

    it 'ends the new session on the contact that holds the identifier and leaves no extra contact' do
      holder = create(:contact, account: account, identifier: 'user-1')

      expect { identify(identity_token: identity_token(claims)) }.not_to change(account.contacts, :count)

      expect(response.parsed_body['id']).to eq(holder.id)
      expect(response_session).to have_attributes(contact_id: holder.id, hmac_verified: true)
    end

    it 'treats an empty source id as none' do
      identify(identity_token: identity_token(claims), source_id: '')

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['source_id']).to be_present
      expect(response_session).to have_attributes(hmac_verified: true)
    end
  end

  context 'with the source id of a session in the inbox' do
    let(:contact) { create(:contact, account: account) }
    let!(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox) }

    it 'identifies and verifies the session when its contact has no identifier' do
      expect { identify(identity_token: identity_token(claims), source_id: contact_inbox.source_id) }.not_to change(account.contacts, :count)

      expect(response.parsed_body).to include('source_id' => contact_inbox.source_id, 'id' => contact.id)
      expect(contact_inbox.reload.hmac_verified).to be(true)
      expect(contact.reload.identifier).to eq('user-1')
    end

    it 'uses the session when its contact has the identifier of the token' do
      contact.update!(identifier: 'user-1')

      identify(identity_token: identity_token(claims), source_id: contact_inbox.source_id)

      expect(response.parsed_body).to include('source_id' => contact_inbox.source_id, 'id' => contact.id)
      expect(contact_inbox.reload.hmac_verified).to be(true)
    end

    it 'returns a new session for a new contact when its contact has another identifier' do
      contact.update!(identifier: 'user-0', name: 'Old Name', email: 'old@example.com')
      contact_inbox.update!(hmac_verified: true)

      identify(identity_token: identity_token(claims), source_id: contact_inbox.source_id)

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['source_id']).not_to eq(contact_inbox.source_id)
      expect(response_session.contact).to have_attributes(identifier: 'user-1', email: 'priya@example.com')
      expect(response_session.hmac_verified).to be(true)
      expect(contact.reload).to have_attributes(identifier: 'user-0', name: 'Old Name', email: 'old@example.com', verified_attributes: {})
      expect(contact_inbox.reload).to have_attributes(contact_id: contact.id, hmac_verified: true)
    end
  end

  context 'with a source id that no session of the inbox has' do
    it 'creates the session with that source id, as contact create does' do
      identify(identity_token: identity_token(claims), source_id: 'client-session-1')

      expect(response.parsed_body['source_id']).to eq('client-session-1')
      expect(response_session.contact.identifier).to eq('user-1')
      expect(response_session.hmac_verified).to be(true)
    end

    it 'does not use the session of another inbox with that source id' do
      other_contact = create(:contact, account: account)
      other_session = create(:contact_inbox, contact: other_contact, inbox: create(:channel_api, account: account).inbox)

      identify(identity_token: identity_token(claims), source_id: other_session.source_id)

      expect(response).to have_http_status(:success)
      expect(response_session.id).not_to eq(other_session.id)
      expect(response.parsed_body['id']).not_to eq(other_contact.id)
      expect(other_session.reload).to have_attributes(contact_id: other_contact.id, hmac_verified: false)
      expect(other_contact.reload.identifier).to be_nil
    end
  end

  context 'when the contact has other sessions' do
    let(:contact) { create(:contact, account: account) }
    let!(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox) }
    let(:second_session) { create(:contact_inbox, contact: contact, inbox: inbox) }
    let(:other_inbox_session) { create(:contact_inbox, contact: contact, inbox: create(:channel_api, account: account).inbox) }

    it 'clears the other verified sessions on the first token and keeps the session that sent it' do
      second_session.update!(hmac_verified: true)
      other_inbox_session.update!(hmac_verified: true)

      identify(identity_token: identity_token(claims), source_id: contact_inbox.source_id)

      expect(contact_inbox.reload.hmac_verified).to be(true)
      expect(second_session.reload.hmac_verified).to be(false)
      expect(other_inbox_session.reload.hmac_verified).to be(false)
    end

    it 'keeps the first session verified when a later token comes from a second session' do
      identify(identity_token: identity_token(claims), source_id: contact_inbox.source_id)

      identify(identity_token: identity_token(claims), source_id: second_session.source_id)

      expect(response).to have_http_status(:success)
      expect(contact_inbox.reload.hmac_verified).to be(true)
      expect(second_session.reload.hmac_verified).to be(true)
    end
  end

  it 'lets the verified session list the conversations of its contact in other inboxes' do
    holder = create(:contact, account: account, identifier: 'user-1')
    other_inbox = create(:channel_api, account: account).inbox
    other_conversation = create(:conversation, account: account, inbox: other_inbox, contact: holder,
                                               contact_inbox: create(:contact_inbox, contact: holder, inbox: other_inbox))

    identify(identity_token: identity_token(claims))
    get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{response.parsed_body['source_id']}/conversations"

    expect(response).to have_http_status(:success)
    expect(response.parsed_body.pluck('uuid')).to contain_exactly(other_conversation.uuid)
  end

  context 'without a valid token' do
    let(:contact) { create(:contact, account: account) }
    let!(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox) }

    def stored_state
      [Contact.count, ContactInbox.count, contact.reload.attributes, contact_inbox.reload.attributes]
    end

    def expect_invalid_token_response
      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).to eq(
        'error' => I18n.t('errors.contact_identity.invalid_token'),
        'error_code' => 'invalid_identity_token'
      )
    end

    def expect_rejected(params)
      expect { identify(**params, source_id: contact_inbox.source_id) }.not_to(change { stored_state })

      expect_invalid_token_response
    end

    it 'rejects a request with no token' do
      expect_rejected({})
    end

    it 'rejects a token signed with another secret' do
      expect_rejected(identity_token: identity_token(claims, secret: 'a' * 64))
    end

    it 'rejects an expired token' do
      expect_rejected(identity_token: identity_token(claims.merge(exp: 1.minute.ago.to_i)))
    end

    it 'rejects a token signed with a key of another inbox' do
      other_key = create(:contact_identity_signing_key, inbox: create(:channel_api, account: account).inbox)

      expect_rejected(identity_token: identity_token(claims, secret: other_key.secret))
    end

    it 'rejects a valid token when the account does not have the signed identity feature' do
      account.disable_features!(ContactIdentity::SigningKey::FEATURE)

      expect_rejected(identity_token: identity_token(claims))
    end

    it 'rejects a token without a source id and creates nothing' do
      expect { identify(identity_token: identity_token(claims, secret: 'a' * 64)) }.not_to change(Contact, :count)

      expect_invalid_token_response
    end
  end

  context 'with a claim that does not hold a valid value' do
    it 'rejects an identifier that is too long' do
      identify(identity_token: identity_token(claims.merge(identifier: 'i' * 256)))

      expect(response).to have_http_status(:unprocessable_entity)
      expect(account.contacts.where(identifier: 'i' * 256)).to be_empty
    end

    it 'drops a bad optional claim and identifies the contact' do
      identify(identity_token: identity_token(claims.merge(email: 'not-an-email')))

      expect(response).to have_http_status(:success)
      expect(response_session.contact).to have_attributes(identifier: 'user-1', email: nil)
      expect(verified_attribute_names(response_session.contact)).to contain_exactly('identifier', 'name', 'phone_number')
    end
  end

  context 'when the inbox requires HMAC' do
    before { api_channel.update!(hmac_mandatory: true) }

    it 'accepts the token without an identifier hash' do
      identify(identity_token: identity_token(claims))

      expect(response).to have_http_status(:success)
      expect(response_session).to have_attributes(hmac_verified: true)
      expect(response_session.contact.identifier).to eq('user-1')
    end
  end

  context 'when the inbox in the URL is not an API inbox' do
    it 'answers not found for the identifier of a website inbox' do
      web_widget = create(:channel_widget, account: account)
      create(:contact_identity_signing_key, inbox: web_widget.inbox)

      identify(identity_token: identity_token(claims), inbox_identifier: web_widget.website_token)

      expect(response).to have_http_status(:not_found)
    end

    it 'answers not found for an unknown identifier' do
      expect { identify(identity_token: identity_token(claims), inbox_identifier: 'unknown-inbox') }.not_to change(Contact, :count)

      expect(response).to have_http_status(:not_found)
    end
  end
end
