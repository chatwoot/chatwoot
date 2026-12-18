require 'rails_helper'

# Chains widget and agent requests to show signed token sign-in from end to end.
# The widget reads only the newest conversation a session may see, so each journey creates conversations in a set order.
RSpec.describe 'Widget signed token identity journeys', type: :request do
  let(:account) { create(:account) }
  let(:web_widget) { create(:channel_widget, account: account) }
  let(:inbox) { web_widget.inbox }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let!(:signing_key) { create(:contact_identity_signing_key, inbox: inbox) }
  let(:browser_a) { new_browser }
  let(:browser_b) { new_browser }

  before { account.enable_features!(ContactIdentity::SigningKey::FEATURE) }

  # A browser that opened the widget. It holds the session and the widget token of that session.
  def new_browser
    contact_inbox = web_widget.create_contact_inbox
    { session: contact_inbox, token: widget_token_for(contact_inbox) }
  end

  def widget_token_for(contact_inbox)
    Widget::TokenService.new(payload: { source_id: contact_inbox.source_id, inbox_id: inbox.id }).generate_token
  end

  def identity_token(claims)
    JWT.encode(claims, signing_key.secret, 'HS256')
  end

  # Returns the browser after the sign-in. A new widget token in the response means a new session.
  def identify(browser, claims)
    post '/api/v1/widget/contact/identify',
         params: { website_token: web_widget.website_token, identity_token: identity_token(claims) },
         headers: { 'X-Auth-Token' => browser[:token] },
         as: :json
    expect(response).to have_http_status(:success)
    new_token = response.parsed_body['widget_auth_token']
    return browser if new_token.blank?

    source_id = Widget::TokenService.new(token: new_token).decode_token[:source_id]
    { session: inbox.contact_inboxes.find_by!(source_id: source_id), token: new_token }
  end

  def set_user(browser, identifier)
    patch '/api/v1/widget/contact/set_user',
          params: { website_token: web_widget.website_token, identifier: identifier,
                    identifier_hash: OpenSSL::HMAC.hexdigest('sha256', web_widget.hmac_token, identifier) },
          headers: { 'X-Auth-Token' => browser[:token] },
          as: :json
  end

  def start_conversation(browser, content)
    post '/api/v1/widget/conversations',
         params: { website_token: web_widget.website_token, message: { content: content } },
         headers: { 'X-Auth-Token' => browser[:token] },
         as: :json
    expect(response).to have_http_status(:success)
    Conversation.find_by!(display_id: response.parsed_body['id'], account_id: account.id)
  end

  def widget_conversation_id(browser)
    get '/api/v1/widget/conversations', params: { website_token: web_widget.website_token }, headers: { 'X-Auth-Token' => browser[:token] }, as: :json
    expect(response).to have_http_status(:success)
    response.parsed_body['id']
  end

  # The id of the conversation each browser reads, in the order given.
  def widget_conversation_ids(*browsers)
    browsers.map { |browser| widget_conversation_id(browser) }
  end

  # The contact, the proven identifier and the verification answer of a session, read from the database.
  def session_state(browser)
    session = browser[:session].reload
    { contact_id: session.contact_id, verified_identifier: session.verified_identifier, verified: session.verified? }
  end

  # The widget adds its own bot messages after the first message, so this returns only what the visitor sent.
  def widget_visitor_messages(browser)
    get '/api/v1/widget/messages', params: { website_token: web_widget.website_token }, headers: { 'X-Auth-Token' => browser[:token] }, as: :json
    expect(response).to have_http_status(:success)
    response.parsed_body['payload'].select { |message| message['message_type'].zero? }.pluck('content')
  end

  def agent_meta_hmac_verified(conversation)
    get "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:success)
    response.parsed_body['meta']['hmac_verified']
  end

  context 'when two browsers sign in with a token for the same identifier' do
    it 'lets the second browser read the conversation of the first' do
      browser_a = identify(self.browser_a, identifier: 'user-1')
      browser_b = identify(self.browser_b, identifier: 'user-1')
      conversation_a = start_conversation(browser_a, 'Hello from A')

      expect(widget_conversation_id(browser_b)).to eq(conversation_a.display_id)
      expect(widget_visitor_messages(browser_b)).to eq(['Hello from A'])
      expect([browser_a, browser_b].map { |browser| browser[:session].reload.slice(:contact_id, :verified_identifier, :hmac_verified) })
        .to all(eq('contact_id' => conversation_a.contact_id, 'verified_identifier' => 'user-1', 'hmac_verified' => false))
    end
  end

  context 'when an HMAC session is on the contact before the first token' do
    it 'removes the access of the HMAC session' do
      browser_c = new_browser
      set_user(browser_c, 'user-1')
      expect(browser_c[:session].reload.hmac_verified).to be(true)

      browser_a = identify(self.browser_a, identifier: 'user-1')
      conversation_a = start_conversation(browser_a, 'Hello from A')

      expect(browser_c[:session].reload).to have_attributes(contact_id: conversation_a.contact_id, hmac_verified: false, verified_identifier: nil)
      expect(widget_conversation_id(browser_c)).to be_nil
      expect(widget_conversation_id(browser_a)).to eq(conversation_a.display_id)
    end
  end

  context 'when an agent changes the identifier of a token identified contact' do
    let(:signed_in_a) { identify(browser_a, identifier: 'user-1', email: 'priya@example.com') }
    let(:signed_in_b) { identify(browser_b, identifier: 'user-1') }
    let!(:conversation_a) { start_conversation(signed_in_a, 'Hello from A') }
    let!(:conversation_b) { start_conversation(signed_in_b, 'Hello from B') }
    let(:contact) { conversation_a.contact }

    before do
      patch "/api/v1/accounts/#{account.id}/contacts/#{contact.id}",
            params: { identifier: 'crm-9981' },
            headers: admin.create_new_auth_token,
            as: :json
    end

    it 'leaves each session with only its own conversation' do
      expect(response).to have_http_status(:success)
      expect(contact.reload.identifier).to eq('crm-9981')
      # Before the edit, A would see B's newer conversation.
      expect(widget_conversation_ids(signed_in_a, signed_in_b)).to eq([conversation_a.display_id, conversation_b.display_id])
      expect(widget_visitor_messages(signed_in_a)).to eq(['Hello from A'])
      expect([agent_meta_hmac_verified(conversation_a), agent_meta_hmac_verified(conversation_b)]).to eq([false, false])
      newer_conversation_a = start_conversation(signed_in_a, 'Newer from A')
      expect(widget_conversation_ids(signed_in_b, signed_in_a)).to eq([conversation_b.display_id, newer_conversation_a.display_id])
    end

    it 'moves A to a new contact when it signs in again with only the identifier' do
      signed_in_again = identify(signed_in_a, identifier: 'user-1')

      new_contact = signed_in_again[:session].reload.contact
      expect(signed_in_again[:session].id).not_to eq(signed_in_a[:session].id)
      expect(new_contact).not_to eq(contact)
      expect(new_contact.identifier).to eq('user-1')
      expect(session_state(signed_in_again)).to eq(contact_id: new_contact.id, verified_identifier: 'user-1', verified: true)
      # The new session starts without history. The old session and B stay on the edited contact and read only their own.
      expect(widget_conversation_ids(signed_in_again, signed_in_a, signed_in_b)).to eq([nil, conversation_a.display_id, conversation_b.display_id])
      expect(contact.reload.identifier).to eq('crm-9981')
    end

    # The old contact holds the signed email as verified and has no verified identifier, so the new contact merges into it.
    # The token then writes user-1 over the identifier the agent set.
    it 'merges A back into the edited contact and replaces the agent edit when the token signs the same email' do
      expect(contact.reload.attribute_verified?(:email)).to be(true)

      signed_in_again = identify(signed_in_a, identifier: 'user-1', email: 'priya@example.com')

      expect(signed_in_again[:session].id).not_to eq(signed_in_a[:session].id)
      expect(contact.reload.identifier).to eq('user-1')
      expect(contact).to be_identity_verified
      expect([signed_in_again, signed_in_a, signed_in_b].map { |browser| session_state(browser) })
        .to all(eq(contact_id: contact.id, verified_identifier: 'user-1', verified: true))
      # Every session can read all the conversations again, so A sees B's newer one.
      expect(widget_conversation_ids(signed_in_again, signed_in_a, signed_in_b)).to all(eq(conversation_b.display_id))
      expect(agent_meta_hmac_verified(conversation_a)).to be(true)
    end
  end

  context 'when one browser signs in as another user' do
    it 'gives the browser a new session that does not see the first user' do
      signed_in_as_user1 = identify(browser_a, identifier: 'user-1')
      conversation_user1 = start_conversation(signed_in_as_user1, 'Hello from user-1')

      signed_in_as_user2 = identify(signed_in_as_user1, identifier: 'user-2')

      expect(signed_in_as_user2[:token]).not_to eq(signed_in_as_user1[:token])
      expect(signed_in_as_user2[:session].reload.contact).not_to eq(conversation_user1.contact)
      expect(session_state(signed_in_as_user2)).to include(verified_identifier: 'user-2', verified: true)
      expect(session_state(signed_in_as_user1)).to eq(contact_id: conversation_user1.contact_id, verified_identifier: 'user-1', verified: true)
      expect(widget_conversation_ids(signed_in_as_user2, signed_in_as_user1)).to eq([nil, conversation_user1.display_id])
    end
  end

  context 'when an agent merges two token identified contacts' do
    it 'keeps access only for the session that proved the identifier the merged contact keeps' do
      user9 = identify(browser_b, identifier: 'user-9')
      user1 = identify(browser_a, identifier: 'user-1')
      conversation_user9 = start_conversation(user9, 'Hello from user-9')
      conversation_user1 = start_conversation(user1, 'Hello from user-1')
      contact_user9 = conversation_user9.contact

      post "/api/v1/accounts/#{account.id}/actions/contact_merge",
           params: { base_contact_id: contact_user9.id, mergee_contact_id: conversation_user1.contact_id },
           headers: admin.create_new_auth_token,
           as: :json

      expect(response).to have_http_status(:success)
      expect(contact_user9.reload.identifier).to eq('user-9')
      expect(session_state(user1)).to eq(contact_id: contact_user9.id, verified_identifier: 'user-1', verified: false)
      expect(session_state(user9)).to eq(contact_id: contact_user9.id, verified_identifier: 'user-9', verified: true)
      # The user-1 conversation is the newest, so user-9 reading its own shows that it cannot read the other one.
      expect(widget_conversation_ids(user9, user1)).to eq([conversation_user9.display_id, conversation_user1.display_id])
      expect(widget_visitor_messages(user1)).to eq(['Hello from user-1'])
      # A newer user-9 conversation shows that user-1 cannot read it either.
      newer_conversation_user9 = start_conversation(user9, 'Newer from user-9')
      expect(widget_conversation_ids(user1, user9)).to eq([conversation_user1.display_id, newer_conversation_user9.display_id])
    end
  end

  context 'when the account does not have the feature' do
    before { account.disable_features!(ContactIdentity::SigningKey::FEATURE) }

    it 'rejects a valid token and still accepts an HMAC sign-in' do
      post '/api/v1/widget/contact/identify',
           params: { website_token: web_widget.website_token, identity_token: identity_token(identifier: 'user-1') },
           headers: { 'X-Auth-Token' => browser_a[:token] },
           as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body['error_code']).to eq('invalid_identity_token')
      expect(browser_a[:session].reload).to have_attributes(verified_identifier: nil, hmac_verified: false)

      set_user(browser_a, 'user-1')

      expect(response).to have_http_status(:success)
      expect(browser_a[:session].reload).to have_attributes(hmac_verified: true)
      expect(browser_a[:session].contact.identifier).to eq('user-1')
    end
  end

  context 'with a conversation of a token verified session' do
    it 'reports the session as verified to agents and webhooks, without the proven identifier' do
      browser = identify(browser_a, identifier: 'user-1')
      conversation = start_conversation(browser, 'Hello')

      expect(agent_meta_hmac_verified(conversation)).to be(true)
      payload = JSON.parse(conversation.reload.webhook_data.to_json)
      expect(payload['meta']['hmac_verified']).to be(true)
      expect(payload['contact_inbox']['hmac_verified']).to be(true)
      expect(payload['contact_inbox']).not_to have_key('verified_identifier')
    end
  end
end
