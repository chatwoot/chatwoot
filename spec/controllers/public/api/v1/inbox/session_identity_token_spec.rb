require 'rails_helper'

# On an inbox that requires identity validation, a signed token in the X-Identity-Token header takes the place of the hash on session requests.
RSpec.describe 'Public Inbox API session requests with a signed token', type: :request do
  let(:api_channel) { create(:channel_api, hmac_mandatory: true) }
  let(:account) { api_channel.account }
  let(:inbox) { api_channel.inbox }
  let!(:signing_key) { create(:contact_identity_signing_key, inbox: inbox) }
  let(:claims) { { identifier: 'user-1', name: 'Priya' } }
  let(:valid_token) { identity_token(claims) }
  let(:invalid_hash_message) { 'HMAC failed: Invalid Identifier Hash Provided' }

  before { account.enable_features!(ContactIdentity::SigningKey::FEATURE) }

  def identity_token(claims, secret: signing_key.secret)
    JWT.encode(claims, secret, 'HS256')
  end

  def hash_for(identifier)
    OpenSSL::HMAC.hexdigest('sha256', api_channel.hmac_token, identifier)
  end

  def token_header(token)
    { 'X-Identity-Token' => token }
  end

  def identify_session
    post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/identify", params: { identity_token: valid_token }, as: :json
    inbox.contact_inboxes.find_by!(source_id: response.parsed_body['source_id'])
  end

  def contact_path(session)
    "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{session.source_id}"
  end

  def send_session_request(request, session, params: {}, token: nil)
    conversation = session.conversations.first ||
                   create(:conversation, account: account, inbox: inbox, contact: session.contact, contact_inbox: session)
    conversation_path = "/conversations/#{conversation.display_id}"
    verb, path, request_params = {
      contact_show: [:get, '', {}],
      contact_update: [:patch, '', { name: 'Changed' }],
      conversation_index: [:get, '/conversations', {}],
      conversation_create: [:post, '/conversations', {}],
      conversation_show: [:get, conversation_path, {}],
      message_index: [:get, "#{conversation_path}/messages", {}],
      message_create: [:post, "#{conversation_path}/messages", { content: 'hello' }]
    }.fetch(request)
    headers = token ? token_header(token) : {}

    public_send(verb, "#{contact_path(session)}#{path}", params: params.merge(request_params), headers: headers)
  end

  def expect_invalid_token
    expect(response).to have_http_status(:unauthorized)
    expect(response.parsed_body).to eq('error' => I18n.t('errors.contact_identity.invalid_token'), 'error_code' => 'invalid_identity_token')
  end

  def expect_invalid_hash
    expect(response).to have_http_status(:unauthorized)
    expect(response.parsed_body).to eq('error' => invalid_hash_message)
  end

  %i[contact_show contact_update conversation_index conversation_create conversation_show message_index message_create].each do |request|
    describe "the #{request} request on a session identified with a token" do
      let!(:session) { identify_session }

      it 'succeeds with a valid token in the header and no hash' do
        send_session_request(request, session, token: valid_token)

        expect(response).to have_http_status(:success)
      end

      it 'answers the hash error without a token or a hash' do
        send_session_request(request, session)

        expect_invalid_hash
      end

      it 'answers the hash error for a valid token sent only as a param' do
        send_session_request(request, session, params: { identity_token: valid_token })

        expect_invalid_hash
      end

      it 'answers the token error for a valid token for another identifier' do
        send_session_request(request, session, token: identity_token(claims.merge(identifier: 'user-2')))

        expect_invalid_token
      end

      it 'answers the token error for an expired token' do
        send_session_request(request, session, token: identity_token(claims.merge(exp: 1.minute.ago.to_i)))

        expect_invalid_token
      end

      it 'answers the token error for a token signed with a key of another inbox' do
        other_key = create(:contact_identity_signing_key, inbox: create(:channel_api, account: account).inbox)

        send_session_request(request, session, token: identity_token(claims, secret: other_key.secret))

        expect_invalid_token
      end

      it 'answers the token error for a valid token when the account does not have the signed identity feature' do
        account.disable_features!(ContactIdentity::SigningKey::FEATURE)

        send_session_request(request, session, token: valid_token)

        expect_invalid_token
      end

      # The verifier refuses a request that sends more than one proof.
      it 'answers the token error for a valid token sent with a valid hash' do
        send_session_request(request, session, params: { identifier: 'user-1', identifier_hash: hash_for('user-1') }, token: valid_token)

        expect_invalid_token
      end
    end
  end

  describe 'a session whose contact has no identifier' do
    let(:session) { create(:contact_inbox, contact: create(:contact, account: account), inbox: inbox) }

    %i[contact_show conversation_index].each do |request|
      it "answers the token error to the #{request} request for any token" do
        send_session_request(request, session, token: valid_token)
        expect_invalid_token

        send_session_request(request, session, token: identity_token(claims.merge(identifier: '')))
        expect_invalid_token
      end
    end
  end

  describe 'the verified flag and the contact values' do
    let(:other_inbox) { create(:channel_api, account: account).inbox }

    %i[contact_show contact_update conversation_index].each do |request|
      it "keeps a verified session verified on the #{request} request" do
        session = identify_session

        send_session_request(request, session, token: valid_token)

        expect(response).to have_http_status(:success)
        expect(session.reload.hmac_verified).to be(true)
      end

      it "keeps an unverified session unverified on the #{request} request" do
        session = identify_session
        session.update!(hmac_verified: false)

        send_session_request(request, session, token: valid_token)

        expect(response).to have_http_status(:success)
        expect(session.reload.hmac_verified).to be(false)
      end
    end

    it 'does not write the claims of the token to the contact' do
      session = identify_session
      contact_before = session.contact.reload.attributes

      get contact_path(session), headers: token_header(identity_token(claims.merge(name: 'Other Name', email: 'other@example.com')))

      expect(response).to have_http_status(:success)
      expect(session.contact.reload.attributes).to eq(contact_before)
    end

    it 'lets a verified session list the conversations of its contact in other inboxes' do
      session = identify_session
      contact = session.contact
      own_conversation = create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: session)
      other_conversation = create(:conversation, account: account, inbox: other_inbox, contact: contact,
                                                 contact_inbox: create(:contact_inbox, contact: contact, inbox: other_inbox))

      get "#{contact_path(session)}/conversations", headers: token_header(valid_token)

      expect(response).to have_http_status(:success)
      expect(response.parsed_body.pluck('uuid')).to contain_exactly(own_conversation.uuid, other_conversation.uuid)
    end

    it 'lets an unverified session list only the conversations of the session' do
      session = identify_session
      session.update!(hmac_verified: false)
      contact = session.contact
      own_conversation = create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: session)
      create(:conversation, account: account, inbox: other_inbox, contact: contact,
                            contact_inbox: create(:contact_inbox, contact: contact, inbox: other_inbox))

      get "#{contact_path(session)}/conversations", headers: token_header(valid_token)

      expect(response).to have_http_status(:success)
      expect(response.parsed_body.pluck('uuid')).to contain_exactly(own_conversation.uuid)
    end
  end

  # The base controller reads a session from contact_id even on contact create, which names no session in its route.
  it 'keeps the hash rule on contact create when the request names a session in contact_id' do
    session = identify_session
    other_contact = create(:contact, account: account, identifier: 'other-user')

    expect do
      post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts",
           params: { contact_id: session.source_id, identifier: 'other-user' }, headers: token_header(valid_token)
    end.not_to change(other_contact.contact_inboxes, :count)

    expect_invalid_hash
  end

  describe 'a legacy client on a contact without verified values' do
    let(:contact) { create(:contact, account: account, identifier: 'legacy-user') }
    let(:session) { create(:contact_inbox, contact: contact, inbox: inbox) }
    let(:hash_params) { { identifier: 'legacy-user', identifier_hash: hash_for('legacy-user') } }

    it 'verifies the session with a valid hash on contact show' do
      get contact_path(session), params: hash_params

      expect(response).to have_http_status(:success)
      expect(session.reload.hmac_verified).to be(true)
    end

    it 'answers the session requests with a valid hash' do
      send_session_request(:conversation_index, session, params: hash_params)
      expect(response).to have_http_status(:success)

      send_session_request(:message_create, session, params: hash_params)
      expect(response).to have_http_status(:success)
    end

    # These requests do not read the token param, so it does not count as a second proof.
    it 'answers the session requests with a valid hash sent with a token param' do
      token_param = { identity_token: identity_token(claims.merge(identifier: 'legacy-user')) }

      send_session_request(:conversation_index, session, params: hash_params.merge(token_param))
      expect(response).to have_http_status(:success)

      send_session_request(:contact_show, session, params: hash_params.merge(token_param))
      expect(response).to have_http_status(:success)
    end

    it 'answers the hash error without a hash' do
      send_session_request(:conversation_index, session)

      expect_invalid_hash
    end
  end

  # Only inboxes that require identity validation read the token on these requests.
  describe 'on an inbox that does not require identity validation' do
    let(:contact) { create(:contact, account: account, identifier: 'user-1') }
    let(:session) { create(:contact_inbox, contact: contact, inbox: inbox) }
    let(:invalid_token) { identity_token(claims, secret: 'a' * 64) }

    before { api_channel.update!(hmac_mandatory: false) }

    %i[contact_show contact_update conversation_index message_create].each do |request|
      it "ignores an invalid token on the #{request} request" do
        send_session_request(request, session, token: invalid_token)

        expect(response).to have_http_status(:success)
        expect(session.reload.hmac_verified).to be(false)
      end
    end

    it 'checks a hash sent with an invalid token as it does without one' do
      get contact_path(session), params: { identifier: 'user-1', identifier_hash: hash_for('user-1') }, headers: token_header(invalid_token)

      expect(response).to have_http_status(:success)
      expect(session.reload.hmac_verified).to be(true)

      get contact_path(session), params: { identifier: 'user-1', identifier_hash: 'wrong' }, headers: token_header(invalid_token)

      expect_invalid_hash
    end
  end
end
