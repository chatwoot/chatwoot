require 'rails_helper'

# Chains widget and agent requests to show how HMAC sign-in behaves for contacts that never used a signed token.
# This file uses only requests and columns that exist on develop, so it can run against that code too.
RSpec.describe 'Widget HMAC identity journeys', type: :request do
  let(:account) { create(:account) }
  let(:web_widget) { create(:channel_widget, account: account) }
  let(:inbox) { web_widget.inbox }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:identifier_hash) { OpenSSL::HMAC.hexdigest('sha256', web_widget.hmac_token, 'user-1') }

  # A browser that opened the widget. It holds the session and the widget token of that session.
  def new_browser
    contact_inbox = web_widget.create_contact_inbox
    { session: contact_inbox, token: widget_token_for(contact_inbox) }
  end

  def widget_token_for(contact_inbox)
    Widget::TokenService.new(payload: { source_id: contact_inbox.source_id, inbox_id: inbox.id }).generate_token
  end

  def set_user(browser, identifier, hash: nil)
    params = { website_token: web_widget.website_token, identifier: identifier }
    params[:identifier_hash] = hash if hash
    patch '/api/v1/widget/contact/set_user', params: params, headers: { 'X-Auth-Token' => browser[:token] }, as: :json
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

  context 'when two browsers sign in with a valid hash' do
    let(:browser_a) { new_browser }
    let(:browser_b) { new_browser }
    let!(:conversation_a) do
      set_user(browser_a, 'user-1', hash: identifier_hash)
      start_conversation(browser_a, 'Hello from A')
    end

    it 'lets the second browser read the conversation of the first' do
      set_user(browser_b, 'user-1', hash: identifier_hash)

      expect(response).to have_http_status(:success)
      expect(browser_b[:session].reload).to have_attributes(contact_id: browser_a[:session].reload.contact_id, hmac_verified: true)
      expect(widget_conversation_id(browser_b)).to eq(conversation_a.display_id)
      expect(widget_visitor_messages(browser_b)).to eq(['Hello from A'])
    end

    it 'puts a browser that sends no hash on the contact without access' do
      browser_c = new_browser

      set_user(browser_c, 'user-1')

      expect(response).to have_http_status(:success)
      expect(browser_c[:session].reload).to have_attributes(contact_id: conversation_a.contact_id, hmac_verified: false)
      expect(widget_conversation_id(browser_c)).to be_nil
      expect(widget_visitor_messages(browser_c)).to eq([])
    end

    it 'rejects a wrong hash and changes nothing' do
      contact_before = browser_b[:session].contact.attributes

      set_user(browser_b, 'user-1', hash: 'wrong-hash')

      expect(response).to have_http_status(:unauthorized)
      expect(browser_b[:session].reload).to have_attributes(hmac_verified: false, contact_id: contact_before['id'])
      expect(browser_b[:session].contact.reload.attributes).to eq(contact_before)
      expect(widget_conversation_id(browser_b)).to be_nil
    end
  end

  context 'when the inbox requires a hash' do
    before { web_widget.update!(hmac_mandatory: true) }

    it 'rejects set_user without a hash' do
      browser = new_browser

      set_user(browser, 'user-1')

      expect(response).to have_http_status(:unauthorized)
      expect(browser[:session].reload.hmac_verified).to be(false)
      expect(browser[:session].contact.reload.identifier).to be_nil
    end
  end

  context 'when an agent merges two contacts with verified sessions' do
    let(:browser_a) { new_browser }
    let(:browser_b) { new_browser }

    it 'keeps both sessions verified, and each reads the conversation of the other' do
      set_user(browser_a, 'user-1', hash: identifier_hash)
      set_user(browser_b, 'user-2', hash: OpenSSL::HMAC.hexdigest('sha256', web_widget.hmac_token, 'user-2'))
      start_conversation(browser_a, 'First from A')
      conversation_b = start_conversation(browser_b, 'Hello from B')
      contact_a = browser_a[:session].reload.contact
      contact_b = browser_b[:session].reload.contact
      expect(contact_a).not_to eq(contact_b)

      post "/api/v1/accounts/#{account.id}/actions/contact_merge",
           params: { base_contact_id: contact_a.id, mergee_contact_id: contact_b.id },
           headers: admin.create_new_auth_token,
           as: :json

      expect(response).to have_http_status(:success)
      sessions = [browser_a[:session].reload, browser_b[:session].reload]
      expect(sessions.map { |session| [session.contact_id, session.hmac_verified] }).to eq([[contact_a.id, true], [contact_a.id, true]])
      # The widget shows only the newest readable conversation, so A starts a newer one between the reads.
      expect(widget_conversation_id(browser_a)).to eq(conversation_b.display_id)
      expect(widget_visitor_messages(browser_a)).to eq(['Hello from B'])
      conversation_a = start_conversation(browser_a, 'Second from A')
      expect(widget_conversation_id(browser_b)).to eq(conversation_a.display_id)
      expect(widget_visitor_messages(browser_b)).to eq(['Second from A'])
    end
  end

  context 'when an agent reads the conversation' do
    it 'reports whether the session of the conversation is verified' do
      verified_browser = new_browser
      unverified_browser = new_browser
      set_user(verified_browser, 'user-1', hash: identifier_hash)
      set_user(unverified_browser, 'user-5')
      verified_conversation = start_conversation(verified_browser, 'Verified')
      unverified_conversation = start_conversation(unverified_browser, 'Unverified')

      expect(agent_meta_hmac_verified(verified_conversation)).to be(true)
      expect(agent_meta_hmac_verified(unverified_conversation)).to be(false)
    end
  end

  context 'with the webhook payload of a conversation' do
    it 'reports the flag of the session and does not expose the proven identifier' do
      verified_browser = new_browser
      unverified_browser = new_browser
      set_user(verified_browser, 'user-1', hash: identifier_hash)
      verified_conversation = start_conversation(verified_browser, 'Verified')
      unverified_conversation = start_conversation(unverified_browser, 'Unverified')

      [[verified_conversation, true], [unverified_conversation, false]].each do |conversation, flag|
        payload = JSON.parse(conversation.reload.webhook_data.to_json)

        expect(payload['meta']['hmac_verified']).to be(flag)
        expect(payload['contact_inbox']['hmac_verified']).to be(flag)
        expect(payload['contact_inbox'].keys).to include('id', 'contact_id', 'inbox_id', 'source_id', 'hmac_verified', 'pubsub_token')
        expect(payload['contact_inbox']).not_to have_key('verified_identifier')
      end
    end
  end
end
