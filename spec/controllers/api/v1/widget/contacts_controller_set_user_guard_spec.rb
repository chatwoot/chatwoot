require 'rails_helper'

# A valid identifier hash does not verify a session for a token identified contact.
# Only a signed token proves that identity.
RSpec.describe 'PATCH /api/v1/widget/contact/set_user with token identified contacts', type: :request do
  let(:account) { create(:account) }
  let(:token_contact) { create(:contact, account: account, name: 'Customer', identifier: 'customer-1', email: 'customer@example.com') }
  let(:token_session) { create(:contact_inbox, contact: token_contact, inbox: web_widget.inbox, hmac_verified: true) }
  let(:token_conversation) do
    create(:conversation, account: account, inbox: web_widget.inbox, contact: token_contact, contact_inbox: token_session)
  end

  before do
    token_contact.assign_verified_attributes({ identifier: 'customer-1', email: 'customer@example.com' }, source: VerifiableAttributes::SOURCE_JWT)
    token_contact.save!
    token_conversation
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

  def set_user(session, identifier)
    identifier_hash = OpenSSL::HMAC.hexdigest('sha256', web_widget.hmac_token, identifier)
    patch '/api/v1/widget/contact/set_user',
          params: { website_token: web_widget.website_token, identifier: identifier, identifier_hash: identifier_hash },
          headers: { 'X-Auth-Token' => widget_token_for(session) },
          as: :json
  end

  # With a hash present, hmac_mandatory does not change the result. The refused cases run on both kinds of inbox to show that.
  shared_examples 'a valid hash that names a token identified contact' do
    context 'when the session belongs to the token identified contact and is not verified' do
      let(:session) { create(:contact_inbox, contact: token_contact, inbox: web_widget.inbox) }

      it 'does not verify the session, so it cannot read the verified conversations' do
        set_user(session, 'customer-1')

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['id']).to eq(token_contact.id)
        expect(session.reload.hmac_verified).to be(false)
        expect(latest_conversation_id(session)).to be_nil
      end
    end

    context 'when the token identified contact holds the identifier and the session belongs to another contact' do
      let(:visitor) { create(:contact, account: account, name: 'Visitor') }
      let(:session) { create(:contact_inbox, contact: visitor, inbox: web_widget.inbox) }

      it 'does not verify the session and keeps it on its own contact' do
        set_user(session, 'customer-1')

        expect(response).to have_http_status(:success)
        expect(session.reload).to have_attributes(hmac_verified: false, contact_id: visitor.id)
        expect(visitor.reload.identifier).to be_nil
        expect(token_contact.reload).to have_attributes(name: 'Customer', identifier: 'customer-1')
        expect(token_contact.contact_inboxes).to contain_exactly(token_session)
      end
    end
  end

  context 'when the inbox does not require identity validation' do
    let(:web_widget) { create(:channel_widget, account: account) }

    it_behaves_like 'a valid hash that names a token identified contact'

    context 'when a token already verified the session' do
      it 'keeps the session verified' do
        set_user(token_session, 'customer-1')

        expect(response).to have_http_status(:success)
        expect(token_session.reload.hmac_verified).to be(true)
        expect(latest_conversation_id(token_session)).to eq(token_conversation.display_id)
      end
    end

    context 'when the token identified contact asks for an identifier that no token identified contact holds' do
      it 'moves the session to a new contact and verifies it' do
        set_user(token_session, 'another-user')

        expect(response).to have_http_status(:success)
        new_contact = Contact.find(response.parsed_body['id'])
        expect(new_contact).not_to eq(token_contact)
        expect(new_contact.identifier).to eq('another-user')
        expect(new_contact.contact_inboxes.first.hmac_verified).to be(true)
        expect(token_session.reload.hmac_verified).to be(true)
      end
    end

    context 'when a contact without verified values holds the identifier' do
      let!(:plain_contact) { create(:contact, account: account, identifier: 'plain-user') }
      let(:session) { create(:contact_inbox, contact: create(:contact, account: account), inbox: web_widget.inbox) }

      it 'verifies the session' do
        set_user(session, 'plain-user')

        expect(response).to have_http_status(:success)
        expect(session.reload).to have_attributes(hmac_verified: true, contact_id: plain_contact.id)
      end
    end
  end

  context 'when the inbox requires identity validation' do
    let(:web_widget) { create(:channel_widget, account: account, hmac_mandatory: true) }

    it_behaves_like 'a valid hash that names a token identified contact'
  end
end
