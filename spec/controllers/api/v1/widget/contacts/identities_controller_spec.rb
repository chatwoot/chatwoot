require 'rails_helper'

RSpec.describe 'POST /api/v1/widget/contact/identify', type: :request do
  let(:account) { create(:account) }
  let(:web_widget) { create(:channel_widget, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: web_widget.inbox) }
  let(:widget_token) { Widget::TokenService.new(payload: { source_id: contact_inbox.source_id, inbox_id: web_widget.inbox.id }).generate_token }
  let!(:signing_key) { create(:contact_identity_signing_key, inbox: web_widget.inbox) }
  let(:claims) { { identifier: 'user-1', name: 'Priya', email: 'priya@example.com', phone_number: '+919999888877' } }

  before { account.enable_features!(ContactIdentity::SigningKey::FEATURE) }

  def identity_token(claims, secret: signing_key.secret, algorithm: 'HS256')
    JWT.encode(claims, secret, algorithm)
  end

  def verified_attribute_names(contact)
    Contact::VERIFIABLE_ATTRIBUTES.select { |attribute| contact.attribute_verified?(attribute) }
  end

  def identify(token, widget_token: self.widget_token)
    post '/api/v1/widget/contact/identify',
         params: { website_token: web_widget.website_token, identity_token: token },
         headers: { 'X-Auth-Token' => widget_token },
         as: :json
  end

  context 'with a valid token' do
    it 'identifies the contact and stores the signed details as verified' do
      identify(identity_token(claims))

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['id']).to eq(contact.id)
      expect(contact.reload).to have_attributes(identifier: 'user-1', name: 'Priya', email: 'priya@example.com', phone_number: '+919999888877')
      expect(verified_attribute_names(contact)).to contain_exactly('identifier', 'name', 'email', 'phone_number')
    end

    it 'marks the session as verified' do
      identify(identity_token(claims))

      expect(contact_inbox.reload.hmac_verified).to be(true)
    end

    it 'writes custom attributes as ordinary values' do
      contact.update!(custom_attributes: { plan: 'free', seats: 3 })

      identify(identity_token(claims.merge(custom_attributes: { plan: 'pro' })))

      expect(contact.reload.custom_attributes).to eq('plan' => 'pro', 'seats' => 3)
      expect(verified_attribute_names(contact)).to contain_exactly('identifier', 'name', 'email', 'phone_number')
    end

    it 'marks a value the contact already stores' do
      contact.update!(identifier: 'user-1', name: 'Priya', email: 'priya@example.com', phone_number: '+919999888877')

      identify(identity_token(claims))

      expect(response).to have_http_status(:success)
      expect(verified_attribute_names(contact.reload)).to contain_exactly('identifier', 'name', 'email', 'phone_number')
    end

    it 'marks the phone number the contact already stores when the token signs another email' do
      contact.update!(identifier: 'user-1', email: 'priya@example.com', phone_number: '+919999888877')

      identify(identity_token(claims.merge(email: 'priya.new@example.com')))

      expect(contact.reload).to have_attributes(email: 'priya.new@example.com', phone_number: '+919999888877')
      expect(contact.attribute_verified?(:phone_number)).to be(true)
    end

    it 'marks the phone number the contact already stores when the token signs its email in another case' do
      contact.update!(identifier: 'user-1', email: 'priya@example.com', phone_number: '+919999888877')

      identify(identity_token(claims.merge(email: 'Priya@Example.com')))

      expect(verified_attribute_names(contact.reload)).to contain_exactly('identifier', 'name', 'email', 'phone_number')
    end

    it 'replaces a verified value when a later token signs another one' do
      identify(identity_token(claims))
      identify(identity_token(claims.merge(email: 'priya.new@example.com')))

      expect(contact.reload.email).to eq('priya.new@example.com')
      expect(contact.attribute_verified?(:email)).to be(true)
    end

    it 'drops claims of the wrong type' do
      identify(identity_token(claims.merge(custom_attributes: 'pro', avatar_url: { url: 'x' }, name: 42)))

      expect(response).to have_http_status(:success)
      expect(contact.reload.identifier).to eq('user-1')
      expect(verified_attribute_names(contact)).to contain_exactly('identifier', 'email', 'phone_number')
    end

    it 'accepts a token that has not expired' do
      identify(identity_token(claims.merge(exp: 5.minutes.from_now.to_i)))

      expect(response).to have_http_status(:success)
    end

    it 'does not store the contact again when the same token is sent again' do
      token = identity_token(claims)
      identify(token)
      allow(Rails.configuration.dispatcher).to receive(:dispatch).and_call_original

      identify(token)

      expect(response).to have_http_status(:success)
      expect(Rails.configuration.dispatcher).not_to have_received(:dispatch).with(Events::Types::CONTACT_UPDATED, any_args)
    end

    it 'keeps the verified values when the session sends other values without a token' do
      identify(identity_token(claims))

      patch '/api/v1/widget/contact',
            params: { website_token: web_widget.website_token, name: 'Someone Else', email: 'someone.else@example.com' },
            headers: { 'X-Auth-Token' => widget_token },
            as: :json

      expect(response).to have_http_status(:success)
      expect(contact.reload).to have_attributes(name: 'Priya', email: 'priya@example.com')
      expect(verified_attribute_names(contact)).to contain_exactly('identifier', 'name', 'email', 'phone_number')
    end

    it 'keeps the session with its contact when a token signs only the identifier' do
      other_contact = create(:contact, account: account, identifier: 'user-9')
      identify(identity_token({ identifier: 'user-1' }))

      patch '/api/v1/widget/contact',
            params: { website_token: web_widget.website_token, identifier: 'user-9' },
            headers: { 'X-Auth-Token' => widget_token },
            as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body['error_code']).to eq(ContactIdentity::ErrorCodes::IDENTITY_TOKEN_REQUIRED)
      expect(contact_inbox.reload.contact_id).to eq(contact.id)
      expect(contact.reload.identifier).to eq('user-1')
      expect(other_contact.reload.identifier).to eq('user-9')
    end
  end

  context 'when the contact has other sessions' do
    let(:other_inbox_session) do
      create(:contact_inbox, contact: contact, inbox: create(:channel_widget, account: account).inbox, hmac_verified: true)
    end
    let(:second_session) { create(:contact_inbox, contact: contact, inbox: web_widget.inbox) }
    let(:second_widget_token) do
      Widget::TokenService.new(payload: { source_id: second_session.source_id, inbox_id: web_widget.inbox.id }).generate_token
    end

    it 'clears the other verified sessions on the first token and keeps the session that sent it' do
      second_session.update!(hmac_verified: true)
      other_inbox_session

      identify(identity_token(claims))

      expect(contact_inbox.reload.hmac_verified).to be(true)
      expect(second_session.reload.hmac_verified).to be(false)
      expect(other_inbox_session.reload.hmac_verified).to be(false)
    end

    it 'keeps the first session verified when a later token comes from a second session' do
      identify(identity_token(claims))

      identify(identity_token(claims), widget_token: second_widget_token)

      expect(response).to have_http_status(:success)
      expect(contact_inbox.reload.hmac_verified).to be(true)
      expect(second_session.reload.hmac_verified).to be(true)
    end
  end

  context 'with a claim that does not hold a valid value' do
    it 'keeps the verified value and its mark when a later token signs a bad optional value' do
      identify(identity_token(claims))

      identify(identity_token(claims.merge(email: 'not-an-email')))

      expect(response).to have_http_status(:success)
      expect(contact.reload.email).to eq('priya@example.com')
      expect(contact.attribute_verified?(:email)).to be(true)
    end

    it 'rejects an identifier that is too long and writes nothing' do
      contact_inbox

      expect { identify(identity_token(claims.merge(identifier: 'i' * 256))) }.not_to(change { contact.reload.attributes })

      expect(response).to have_http_status(:unprocessable_entity)
      expect(contact_inbox.reload.hmac_verified).to be(false)
    end

    it 'keeps the session with its contact when the identify fails after the session would move' do
      contact.update!(identifier: 'user-0')
      contact_inbox

      identify(identity_token(claims.merge(identifier: 'i' * 256)))

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['widget_auth_token']).to be_nil
      expect(contact_inbox.reload).to have_attributes(contact_id: contact.id, hmac_verified: false)
    end
  end

  context 'when a write fails' do
    it 'leaves the session unverified' do
      phone_holder = create(:contact, account: account, identifier: 'user-9', phone_number: '+919999888877')
      phone_holder.email = 'not-an-email'
      phone_holder.save!(validate: false)

      identify(identity_token(claims))

      expect(response).to have_http_status(:unprocessable_entity)
      expect(contact_inbox.reload.hmac_verified).to be(false)
      expect(contact.reload).to have_attributes(identifier: nil, verified_attributes: {})
    end
  end

  context 'when a visitor without a token reaches the contact' do
    let(:visitor_contact_inbox) { create(:contact_inbox, contact: create(:contact, account: account), inbox: web_widget.inbox) }
    let(:visitor_token) do
      Widget::TokenService.new(payload: { source_id: visitor_contact_inbox.source_id, inbox_id: web_widget.inbox.id }).generate_token
    end

    def visitor_request(path, params)
      patch path, params: { website_token: web_widget.website_token }.merge(params), headers: { 'X-Auth-Token' => visitor_token }, as: :json
    end

    before do
      identify(identity_token(claims))
      visitor_request('/api/v1/widget/contact/set_user', identifier: 'user-1')
    end

    it 'does not let the visitor change the identifier of the contact' do
      visitor_request('/api/v1/widget/contact', identifier: 'someone-else')

      expect(response).to have_http_status(:success)
      expect(contact.reload.identifier).to eq('user-1')
    end

    it 'still finds the contact when its owner sends a token again' do
      visitor_request('/api/v1/widget/contact', identifier: 'someone-else')

      identify(identity_token(claims))

      expect(response.parsed_body['id']).to eq(contact.id)
      expect(contact.reload).to have_attributes(email: 'priya@example.com', phone_number: '+919999888877')
    end

    it 'does not let the visitor merge the contact into another identified contact' do
      other_contact = create(:contact, account: account, identifier: 'user-9')

      visitor_request('/api/v1/widget/contact', identifier: 'user-9')

      expect(contact.reload.identifier).to eq('user-1')
      expect(other_contact.reload.email).to be_nil
    end
  end

  context 'when the session belongs to another identified contact' do
    before { contact.update!(identifier: 'user-0') }

    it 'moves the session to a new contact and returns its session token' do
      identify(identity_token(claims))

      expect(response).to have_http_status(:success)
      body = response.parsed_body
      expect(body['id']).not_to eq(contact.id)
      expect(body['widget_auth_token']).to be_present
      expect(Contact.find(body['id']).identifier).to eq('user-1')
      expect(contact.reload.identifier).to eq('user-0')
    end

    it 'leaves the old contact and its session as they were' do
      contact.update!(name: 'Old Name', email: 'old@example.com')
      contact_inbox.update!(hmac_verified: true)

      identify(identity_token(claims))

      new_session = ContactInbox.find_by!(contact_id: response.parsed_body['id'])
      session_payload = Widget::TokenService.new(token: response.parsed_body['widget_auth_token']).decode_token
      expect(session_payload[:source_id]).to eq(new_session.source_id)
      expect(new_session.hmac_verified).to be(true)
      expect(contact.reload).to have_attributes(identifier: 'user-0', name: 'Old Name', email: 'old@example.com', verified_attributes: {})
      expect(contact_inbox.reload).to have_attributes(contact_id: contact.id, hmac_verified: true)
    end

    it 'returns to the same contact for each identifier' do
      identify(identity_token(claims))
      first_user = response.parsed_body

      identify(identity_token({ identifier: 'user-2' }), widget_token: first_user['widget_auth_token'])
      second_user = response.parsed_body

      identify(identity_token(claims), widget_token: second_user['widget_auth_token'])

      expect(second_user['id']).not_to eq(first_user['id'])
      expect(response.parsed_body['id']).to eq(first_user['id'])
    end

    it 'keeps the session verified when it returns to a token identified contact' do
      identify(identity_token(claims))
      first_user = response.parsed_body

      identify(identity_token({ identifier: 'user-2' }), widget_token: first_user['widget_auth_token'])
      identify(identity_token(claims), widget_token: response.parsed_body['widget_auth_token'])

      sessions = Contact.find(first_user['id']).contact_inboxes
      expect(sessions.pluck(:hmac_verified)).to eq([true, true])
    end
  end

  context 'when another contact has the signed email' do
    it 'merges with a contact that has no identifier' do
      email_contact = create(:contact, account: account, email: 'priya@example.com')

      identify(identity_token(claims))

      expect(response.parsed_body['id']).to eq(email_contact.id)
      expect(email_contact.reload).to have_attributes(identifier: 'user-1', email: 'priya@example.com')
      expect(email_contact.attribute_verified?(:email)).to be(true)
    end

    it 'takes the email from an identified contact whose email is not verified' do
      other_contact = create(:contact, account: account, identifier: 'user-9', email: 'priya@example.com')
      allow(Rails.logger).to receive(:info)

      identify(identity_token(claims))

      expect(response).to have_http_status(:success)
      expect(contact.reload.email).to eq('priya@example.com')
      expect(contact.attribute_verified?(:email)).to be(true)
      expect(other_contact.reload).to have_attributes(identifier: 'user-9', email: nil)
      expect(Rails.logger).to have_received(:info).with(/Moved email from contact #{other_contact.id} to contact #{contact.id}/)
      expect(Rails.logger).not_to have_received(:info).with(/priya@example.com/)
    end

    it 'takes the phone number from an identified contact whose phone number is not verified' do
      other_contact = create(:contact, account: account, identifier: 'user-9', phone_number: '+919999888877')

      identify(identity_token(claims))

      expect(contact.reload.phone_number).to eq('+919999888877')
      expect(contact.attribute_verified?(:phone_number)).to be(true)
      expect(other_contact.reload.phone_number).to be_nil
    end

    it 'leaves the phone number with a contact that has no identifier and another email' do
      phone_contact = create(:contact, account: account, phone_number: '+919999888877', email: 'someone.else@example.com')
      allow(Rails.logger).to receive(:info)

      identify(identity_token(claims))

      expect(response).to have_http_status(:success)
      expect(contact.reload).to have_attributes(identifier: 'user-1', email: 'priya@example.com', phone_number: nil)
      expect(verified_attribute_names(contact)).to contain_exactly('identifier', 'name', 'email')
      expect(phone_contact.reload).to have_attributes(phone_number: '+919999888877', email: 'someone.else@example.com')
      expect(Rails.logger).to have_received(:info)
        .with(/Skipped phone_number claim for contact #{contact.id}: contact #{phone_contact.id} holds it with another email/)
    end

    it 'leaves the email with a token identified contact whose email is verified' do
      other_contact = create(:contact, account: account)
      other_contact.assign_verified_attributes({ identifier: 'user-9', email: 'priya@example.com' }, source: 'jwt')
      other_contact.save!
      allow(Rails.logger).to receive(:info)

      identify(identity_token(claims))

      expect(response).to have_http_status(:success)
      expect(contact.reload).to have_attributes(identifier: 'user-1', name: 'Priya', email: nil)
      expect(verified_attribute_names(contact)).to contain_exactly('identifier', 'name', 'phone_number')
      expect(other_contact.reload.email).to eq('priya@example.com')
      expect(Rails.logger).to have_received(:info)
        .with(/Skipped email claim for contact #{contact.id}: contact #{other_contact.id} holds it as verified/)
    end

    it 'brings the session back to its contact when the contact keeps the verified email under an edited identifier' do
      identify(identity_token(claims))
      contact.update!(identifier: 'crm-9981')

      identify(identity_token(claims))

      expect(response.parsed_body['id']).to eq(contact.id)
      expect(contact.reload.identifier).to eq('user-1')
      expect(contact.attribute_verified?(:identifier)).to be(true)
      expect(account.contacts.count).to eq(1)
      new_session_source_id = Widget::TokenService.new(token: response.parsed_body['widget_auth_token']).decode_token[:source_id]
      expect(contact.contact_inboxes.find_by!(source_id: new_session_source_id).hmac_verified).to be(true)
      expect(contact_inbox.reload).to have_attributes(contact_id: contact.id, hmac_verified: false)
    end
  end

  context 'without a valid token' do
    def expect_unchanged_session
      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body['error_code']).to eq('invalid_identity_token')
      expect(contact_inbox.reload.hmac_verified).to be(false)
      expect(contact.reload).to have_attributes(identifier: nil, verified_attributes: {})
    end

    it 'rejects a request with no token' do
      identify(nil)

      expect_unchanged_session
    end

    it 'rejects a token signed with another secret' do
      identify(identity_token(claims, secret: 'a' * 64))

      expect_unchanged_session
    end

    it 'rejects an expired token' do
      identify(identity_token(claims.merge(exp: 1.minute.ago.to_i)))

      expect_unchanged_session
    end

    it 'rejects an unsigned token' do
      identify(identity_token(claims, secret: nil, algorithm: 'none'))

      expect_unchanged_session
    end

    it 'does not accept an identifier hash in place of a token' do
      identifier_hash = OpenSSL::HMAC.hexdigest('sha256', web_widget.hmac_token, 'user-1')

      post '/api/v1/widget/contact/identify',
           params: { website_token: web_widget.website_token, identifier: 'user-1', identifier_hash: identifier_hash },
           headers: { 'X-Auth-Token' => widget_token },
           as: :json

      expect_unchanged_session
    end
  end

  context 'when the account does not have the signed identity feature' do
    before { account.disable_features!(ContactIdentity::SigningKey::FEATURE) }

    it 'rejects a valid token as it rejects an invalid one' do
      contact_inbox

      expect { identify(identity_token(claims)) }.not_to(change { contact.reload.attributes })

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).to eq('error' => I18n.t('errors.contact_identity.invalid_token'), 'error_code' => 'invalid_identity_token')
      expect(contact_inbox.reload.hmac_verified).to be(false)
    end
  end

  context 'when the inbox has no signing key' do
    before { signing_key.destroy! }

    it 'rejects a signed token' do
      identify(identity_token(claims, secret: 'a' * 64))

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body['error_code']).to eq('invalid_identity_token')
    end

    it 'rejects an unsigned token' do
      identify(identity_token(claims, secret: nil, algorithm: 'none'))

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body['error_code']).to eq('invalid_identity_token')
    end
  end
end
