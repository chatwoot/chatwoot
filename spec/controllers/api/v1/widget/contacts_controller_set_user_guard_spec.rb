require 'rails_helper'

# Only a signed token can identify a contact that has a verified value.
# A legacy set_user, or an update that names an identifier, is refused when it would land on such a contact.
RSpec.describe 'Widget legacy identify requests for contacts with verified values', type: :request do
  let(:account) { create(:account) }
  let(:token_contact) { create(:contact, account: account, name: 'Customer', identifier: 'customer-1', email: 'customer@example.com') }
  let(:token_session) { create(:contact_inbox, contact: token_contact, inbox: web_widget.inbox, hmac_verified: true) }
  let(:token_conversation) do
    create(:conversation, account: account, inbox: web_widget.inbox, contact: token_contact, contact_inbox: token_session)
  end
  let(:visitor) { create(:contact, account: account, name: 'Visitor') }
  let(:visitor_session) { create(:contact_inbox, contact: visitor, inbox: web_widget.inbox) }

  before do
    token_contact.assign_verified_attributes({ identifier: 'customer-1', email: 'customer@example.com' }, source: VerifiableAttributes::SOURCE_JWT)
    token_contact.save!
    token_conversation
    visitor_session
  end

  def widget_token_for(session)
    Widget::TokenService.new(payload: { source_id: session.source_id, inbox_id: web_widget.inbox.id }).generate_token
  end

  def latest_conversation_id(session)
    get '/api/v1/widget/conversations',
        params: { website_token: web_widget.website_token },
        headers: { 'X-Auth-Token' => widget_token_for(session) },
        as: :json
    response.parsed_body['id']
  end

  def hash_for(identifier)
    OpenSSL::HMAC.hexdigest('sha256', web_widget.hmac_token, identifier)
  end

  # Pass identifier_hash: nil to send no hash.
  def set_user(session, identifier, identifier_hash: hash_for(identifier))
    patch '/api/v1/widget/contact/set_user',
          params: { website_token: web_widget.website_token, identifier: identifier, identifier_hash: identifier_hash }.compact,
          headers: { 'X-Auth-Token' => widget_token_for(session) },
          as: :json
  end

  def update_contact(session, attributes)
    patch '/api/v1/widget/contact',
          params: { website_token: web_widget.website_token }.merge(attributes),
          headers: { 'X-Auth-Token' => widget_token_for(session) },
          as: :json
  end

  def stored_rows
    { contacts: Contact.order(:id).map(&:attributes), sessions: ContactInbox.order(:id).map(&:attributes) }
  end

  # The request writes nothing: no new contact or session, no changed value, and no changed flag.
  def expect_refused_without_writes(error_code: ContactIdentity::ErrorCodes::IDENTITY_TOKEN_REQUIRED)
    rows_before = stored_rows

    yield

    expect(response).to have_http_status(:unauthorized)
    expect(response.parsed_body['error_code']).to eq(error_code)
    expect(stored_rows).to eq(rows_before)
  end

  def expect_token_required(&)
    expect_refused_without_writes(&)
    expect(response.parsed_body['error']).to eq(I18n.t('errors.contact_identity.token_required'))
  end

  # With a valid hash, hmac_mandatory does not change the result. These cases run on both kinds of inbox to show that.
  shared_examples 'a valid hash that lands on a contact with verified values' do
    it 'refuses set_user from an unverified session of the contact' do
      session = create(:contact_inbox, contact: token_contact, inbox: web_widget.inbox)

      expect_token_required { set_user(session, 'customer-1') }
      expect(latest_conversation_id(session)).to be_nil
    end

    it 'refuses set_user from a session of another contact for the identifier of the contact' do
      expect_token_required { set_user(visitor_session, 'customer-1') }
    end

    it 'refuses set_user from a session that a token verified for the same contact' do
      expect_token_required { set_user(token_session, 'customer-1') }
    end

    it 'refuses an update that names the identifier of the contact' do
      expect_token_required { update_contact(visitor_session, identifier: 'customer-1', identifier_hash: hash_for('customer-1'), name: 'Visitor') }
    end

    # An agent or an integration changed the identifier after a token verified it. The email mark still counts.
    context 'when the identifier of the contact changed to another identifier' do
      before { token_contact.update!(identifier: 'crm-9981') }

      it 'refuses set_user from a session of another contact for the new identifier' do
        expect_token_required { set_user(visitor_session, 'crm-9981') }
      end

      it 'refuses set_user from an unverified session of the contact for its new identifier' do
        session = create(:contact_inbox, contact: token_contact, inbox: web_widget.inbox)

        expect_token_required { set_user(session, 'crm-9981') }
      end

      it 'refuses an update from an unverified session of the contact that names another identifier' do
        session = create(:contact_inbox, contact: token_contact, inbox: web_widget.inbox)

        expect_token_required { update_contact(session, identifier: 'new-user', identifier_hash: hash_for('new-user')) }
      end
    end

    context 'when the identifier of the contact changed to blank' do
      let!(:session) { create(:contact_inbox, contact: token_contact, inbox: web_widget.inbox) }

      before { token_contact.update!(identifier: nil) }

      it 'refuses set_user from an unverified session of the contact, because the session stays on the contact' do
        expect_token_required { set_user(session, 'new-user') }
      end

      it 'refuses an update from an unverified session of the contact that names an identifier' do
        expect_token_required { update_contact(session, identifier: 'new-user', identifier_hash: hash_for('new-user')) }
      end
    end
  end

  shared_examples 'a wrong hash for the identifier of a contact with verified values' do
    it 'refuses set_user with the hash error' do
      expect_refused_without_writes(error_code: nil) { set_user(visitor_session, 'customer-1', identifier_hash: 'wrong') }
      expect(response.parsed_body['error']).to eq('HMAC failed: Invalid Identifier Hash Provided')
    end

    it 'refuses an update with the hash error' do
      expect_refused_without_writes(error_code: nil) do
        update_contact(visitor_session, identifier: 'customer-1', identifier_hash: 'wrong')
      end
    end
  end

  context 'when the inbox does not require identity validation' do
    let(:web_widget) { create(:channel_widget, account: account) }

    it_behaves_like 'a valid hash that lands on a contact with verified values'
    it_behaves_like 'a wrong hash for the identifier of a contact with verified values'

    context 'when the request has no hash' do
      it 'refuses set_user for the identifier of the contact' do
        expect_token_required { set_user(visitor_session, 'customer-1', identifier_hash: nil) }
      end

      it 'refuses set_user from a session of the contact' do
        expect_token_required { set_user(token_session, 'customer-1', identifier_hash: nil) }
      end

      it 'refuses an update that names the identifier of the contact' do
        expect_token_required { update_contact(visitor_session, identifier: 'customer-1', name: 'Visitor') }
      end
    end

    context 'when a token identified contact asks for an identifier that no contact with verified values holds' do
      it 'moves the session to a new contact and verifies it' do
        set_user(token_session, 'another-user')

        expect(response).to have_http_status(:success)
        new_contact = Contact.find(response.parsed_body['id'])
        expect(new_contact).not_to eq(token_contact)
        expect(new_contact.identifier).to eq('another-user')
        expect(new_contact.contact_inboxes.first.hmac_verified).to be(true)
        expect(token_session.reload.hmac_verified).to be(true)
        expect(token_contact.reload).to have_attributes(identifier: 'customer-1', name: 'Customer')
      end
    end

    context 'when the identifier of the contact changed and its session asks for an identifier that no contact with verified values holds' do
      it 'moves the session to a new contact and verifies it' do
        token_contact.update!(identifier: 'crm-9981')
        session = create(:contact_inbox, contact: token_contact, inbox: web_widget.inbox)

        set_user(session, 'another-user')

        expect(response).to have_http_status(:success)
        new_contact = Contact.find(response.parsed_body['id'])
        expect(new_contact).not_to eq(token_contact)
        expect(new_contact.contact_inboxes.first.hmac_verified).to be(true)
        expect(session.reload).to have_attributes(contact_id: token_contact.id, hmac_verified: false)
      end
    end

    context 'when a contact without verified values holds the identifier' do
      let!(:plain_contact) { create(:contact, account: account, identifier: 'plain-user') }

      it 'verifies the session' do
        set_user(visitor_session, 'plain-user')

        expect(response).to have_http_status(:success)
        expect(visitor_session.reload).to have_attributes(hmac_verified: true, contact_id: plain_contact.id)
      end
    end

    context 'when an update names no identifier' do
      it 'updates the contact of a session that a token verified' do
        update_contact(token_session, name: 'Changed')

        expect(response).to have_http_status(:success)
        expect(token_contact.reload).to have_attributes(name: 'Changed', identifier: 'customer-1', email: 'customer@example.com')
        expect(token_session.reload.hmac_verified).to be(true)
      end
    end
  end

  context 'when the inbox requires identity validation' do
    let(:web_widget) { create(:channel_widget, account: account, hmac_mandatory: true) }

    it_behaves_like 'a valid hash that lands on a contact with verified values'
    it_behaves_like 'a wrong hash for the identifier of a contact with verified values'

    it 'refuses set_user without a hash with the hash error' do
      expect_refused_without_writes(error_code: nil) { set_user(visitor_session, 'customer-1', identifier_hash: nil) }
    end
  end
end
