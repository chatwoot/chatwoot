require 'rails_helper'

# Chains admin and widget requests to show the signing key lifecycle from end to end.
# Every key here is made through the API, and every token is signed with the secret from the create response.
RSpec.describe 'Inbox signing key journeys', type: :request do
  let(:account) { create(:account) }
  let(:web_widget) { create(:channel_widget, account: account) }
  let(:inbox) { web_widget.inbox }
  let(:admin) { create(:user, account: account, role: :administrator) }

  before { account.enable_features!(ContactIdentity::SigningKey::FEATURE) }

  def keys_url(target_inbox = inbox, target_account = account)
    "/api/v1/accounts/#{target_account.id}/inboxes/#{target_inbox.id}/signing_keys"
  end

  def create_key(target_inbox = inbox, user: admin)
    post keys_url(target_inbox), headers: user.create_new_auth_token, as: :json
    response.parsed_body
  end

  def list_keys(target_inbox = inbox, user: admin)
    get keys_url(target_inbox), headers: user.create_new_auth_token, as: :json
    response.parsed_body
  end

  def delete_key(key_id, target_inbox = inbox, user: admin)
    delete "#{keys_url(target_inbox)}/#{key_id}", headers: user.create_new_auth_token, as: :json
  end

  # A browser that opened the widget. It holds the session and the widget token of that session.
  def new_browser(widget = web_widget)
    contact_inbox = widget.create_contact_inbox
    token = Widget::TokenService.new(payload: { source_id: contact_inbox.source_id, inbox_id: widget.inbox.id }).generate_token
    { session: contact_inbox, token: token, widget: widget }
  end

  def identity_token(secret, identifier)
    JWT.encode({ identifier: identifier }, secret, 'HS256')
  end

  # Posts a signed token from a fresh browser and returns that browser.
  def identify_with(secret, identifier: 'user-1', browser: new_browser)
    post '/api/v1/widget/contact/identify',
         params: { website_token: browser[:widget].website_token, identity_token: identity_token(secret, identifier) },
         headers: { 'X-Auth-Token' => browser[:token] },
         as: :json
    browser
  end

  def expect_sign_in(secret, identifier: 'user-1')
    browser = identify_with(secret, identifier: identifier)
    expect(response).to have_http_status(:success)
    expect(browser[:session].reload).to have_attributes(verified_identifier: identifier)
    expect(browser[:session]).to be_verified
    browser
  end

  def expect_refused(secret, identifier: 'user-1', browser: new_browser)
    identify_with(secret, identifier: identifier, browser: browser)
    expect(response).to have_http_status(:unauthorized)
    expect(response.parsed_body['error_code']).to eq('invalid_identity_token')
    expect(browser[:session].reload.verified_identifier).to be_nil
  end

  def start_conversation(browser, content)
    post '/api/v1/widget/conversations',
         params: { website_token: browser[:widget].website_token, message: { content: content } },
         headers: { 'X-Auth-Token' => browser[:token] },
         as: :json
    expect(response).to have_http_status(:success)
    Conversation.find_by!(display_id: response.parsed_body['id'], account_id: account.id)
  end

  def widget_conversation_id(browser)
    get '/api/v1/widget/conversations',
        params: { website_token: browser[:widget].website_token },
        headers: { 'X-Auth-Token' => browser[:token] },
        as: :json
    expect(response).to have_http_status(:success)
    response.parsed_body['id']
  end

  def set_user(browser, identifier, hash)
    patch '/api/v1/widget/contact/set_user',
          params: { website_token: browser[:widget].website_token, identifier: identifier, identifier_hash: hash },
          headers: { 'X-Auth-Token' => browser[:token] },
          as: :json
  end

  def stored_key_ids(target_inbox = inbox)
    ContactIdentity::SigningKey.where(inbox_id: target_inbox.id).order(:id).ids
  end

  context 'when an admin creates a key' do
    it 'signs a widget visitor in with a token from the returned secret' do
      key = create_key

      expect(response).to have_http_status(:success)
      expect(key['secret']).to start_with('cw_sk_')
      browser = expect_sign_in(key['secret'])
      expect(browser[:session].contact.identifier).to eq('user-1')
    end
  end

  context 'when an admin rotates keys' do
    it 'accepts tokens from every live key and refuses tokens from a deleted key', :aggregate_failures do
      key1 = create_key
      expect_sign_in(key1['secret'], identifier: 'user-1')

      key2 = create_key
      expect(response).to have_http_status(:success)
      expect_sign_in(key1['secret'], identifier: 'user-2')
      expect_sign_in(key2['secret'], identifier: 'user-3')

      create_key
      expect(response).to have_http_status(:unprocessable_content)
      expect(stored_key_ids).to eq([key1['id'], key2['id']])

      delete_key(key1['id'])
      expect(response).to have_http_status(:success)
      expect_refused(key1['secret'], identifier: 'user-4')
      expect_sign_in(key2['secret'], identifier: 'user-5')

      key3 = create_key
      expect(response).to have_http_status(:success)
      expect(stored_key_ids).to eq([key2['id'], key3['id']])
    end
  end

  context 'when the admin deletes the last key' do
    it 'refuses new sign-ins and keeps a session that signed in before the delete', :aggregate_failures do
      key = create_key
      browser = expect_sign_in(key['secret'])
      conversation = start_conversation(browser, 'Hello before the delete')

      delete_key(key['id'])
      expect(response).to have_http_status(:success)
      expect(stored_key_ids).to be_empty

      expect_refused(key['secret'])
      # Deleting a key only stops new sign-ins. The session that already signed in keeps its proof.
      expect(browser[:session].reload).to be_verified
      expect(widget_conversation_id(browser)).to eq(conversation.display_id)
    end
  end

  context 'when a key is created' do
    it 'returns the secret only in the create response', :aggregate_failures do
      key = create_key
      secret = key['secret']
      expect(key['secret_suffix']).to eq(secret.last(4))

      get keys_url, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['payload']).to eq([key.except('secret')])
      expect(response.body).not_to include(secret)

      get "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:success)
      expect(response.body).not_to include(secret)

      get "/api/v1/accounts/#{account.id}/inboxes", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:success)
      expect(response.body).not_to include(secret)
    end
  end

  context 'with two inboxes in the account' do
    let(:other_widget) { create(:channel_widget, account: account) }
    let(:other_inbox) { other_widget.inbox }

    it 'refuses a token signed with a key of another inbox' do
      key = create_key

      expect_refused(key['secret'], browser: new_browser(other_widget))
    end

    it 'does not delete a key of another inbox through this inbox URL' do
      other_key = create_key(other_inbox)

      delete_key(other_key['id'])

      expect(response).to have_http_status(:not_found)
      expect(stored_key_ids(other_inbox)).to eq([other_key['id']])
    end
  end

  context 'with an admin of another account' do
    let(:other_admin) { create(:user, account: create(:account), role: :administrator) }

    it 'cannot list, create or delete the keys of the inbox', :aggregate_failures do
      key = create_key

      list_keys(user: other_admin)
      expect(response).to have_http_status(:unauthorized)
      expect(response.body).not_to include(key['secret_suffix'])

      create_key(user: other_admin)
      expect(response).to have_http_status(:unauthorized)

      delete_key(key['id'], user: other_admin)
      expect(response).to have_http_status(:unauthorized)

      expect(stored_key_ids).to eq([key['id']])
    end
  end

  context 'with an agent of the account' do
    let(:agent) { create(:user, account: account, role: :agent) }

    it 'cannot list, create or delete keys', :aggregate_failures do
      key = create_key

      list_keys(user: agent)
      expect(response).to have_http_status(:unauthorized)

      create_key(user: agent)
      expect(response).to have_http_status(:unauthorized)

      delete_key(key['id'], user: agent)
      expect(response).to have_http_status(:unauthorized)

      expect(stored_key_ids).to eq([key['id']])
    end
  end

  context 'when the feature is turned off and on again' do
    it 'blocks the endpoints and the token while off, and keeps the keys', :aggregate_failures do
      key = create_key
      expect_sign_in(key['secret'], identifier: 'user-1')

      account.disable_features!(ContactIdentity::SigningKey::FEATURE)
      list_keys
      expect(response).to have_http_status(:unauthorized)
      create_key
      expect(response).to have_http_status(:unauthorized)
      delete_key(key['id'])
      expect(response).to have_http_status(:unauthorized)
      expect_refused(key['secret'], identifier: 'user-1')
      expect(stored_key_ids).to eq([key['id']])

      account.enable_features!(ContactIdentity::SigningKey::FEATURE)
      expect(list_keys['payload'].pluck('id')).to eq([key['id']])
      expect_sign_in(key['secret'], identifier: 'user-1')
    end
  end

  context 'with inboxes of different channel types' do
    let(:api_inbox) { create(:channel_api, account: account).inbox }
    let(:email_inbox) { create(:inbox, :with_email, account: account) }

    it 'creates a key on a website inbox and an API inbox and refuses an email inbox', :aggregate_failures do
      create_key(inbox)
      expect(response).to have_http_status(:success)

      create_key(api_inbox)
      expect(response).to have_http_status(:success)
      expect(stored_key_ids(api_inbox).size).to eq(1)

      create_key(email_inbox)
      expect(response).to have_http_status(:unprocessable_content)
      expect(stored_key_ids(email_inbox)).to be_empty
    end
  end

  context 'when an inbox is deleted' do
    it 'deletes its keys too' do
      key_ids = [create_key['id'], create_key['id']]
      expect(stored_key_ids).to eq(key_ids)

      perform_enqueued_jobs do
        delete "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}", headers: admin.create_new_auth_token, as: :json
      end

      expect(response).to have_http_status(:success)
      expect(Inbox.exists?(inbox.id)).to be(false)
      expect(ContactIdentity::SigningKey.where(id: key_ids)).to be_empty
    end
  end

  context 'with HMAC identity validation' do
    let(:identifier_hash) { OpenSSL::HMAC.hexdigest('sha256', web_widget.hmac_token, 'user-1') }

    it 'keeps the HMAC token and the mandatory flag when keys are created and deleted' do
      web_widget.update!(hmac_mandatory: true)
      hmac_before = web_widget.reload.hmac_token

      key = create_key
      create_key
      delete_key(key['id'])

      expect(web_widget.reload).to have_attributes(hmac_token: hmac_before, hmac_mandatory: true)
    end

    it 'verifies a contact with a valid hash and refuses a wrong hash on an inbox with keys', :aggregate_failures do
      create_key
      browser = new_browser

      set_user(browser, 'user-1', 'wrong-hash')
      expect(response).to have_http_status(:unauthorized)
      expect(browser[:session].reload.hmac_verified).to be(false)

      set_user(browser, 'user-1', identifier_hash)
      expect(response).to have_http_status(:success)
      expect(browser[:session].reload).to have_attributes(hmac_verified: true, verified_identifier: nil)
      expect(browser[:session]).to be_verified
    end

    it 'refuses a hash computed with a signing key secret' do
      key = create_key
      browser = new_browser

      set_user(browser, 'user-1', OpenSSL::HMAC.hexdigest('sha256', key['secret'], 'user-1'))

      expect(response).to have_http_status(:unauthorized)
      expect(browser[:session].reload.hmac_verified).to be(false)
    end

    it 'refuses a token signed with the HMAC token' do
      create_key

      expect_refused(web_widget.hmac_token)
    end
  end
end
