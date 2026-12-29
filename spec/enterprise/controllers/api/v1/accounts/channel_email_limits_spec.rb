require 'rails_helper'

RSpec.describe 'Email channel limits for trial accounts', type: :request do
  let(:account) { create(:account, custom_attributes: { 'trial_started_at' => 1.day.ago.iso8601, 'subscription_status' => 'trialing' }) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:channel_email, account: account).inbox }
  let(:contact_inbox) { create(:contact_inbox, inbox: inbox, contact: create(:contact, account: account, email: 'someone@example.com')) }

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
    InstallationConfig.where(name: 'ACCOUNT_CHANNEL_EMAILS_LIMIT').first_or_create(value: 1)
    account.reserve_channel_email_send_capacity(1)
  end

  it 'rejects a reply once the daily limit is reached' do
    conversation = create(:conversation, account: account, inbox: inbox, contact_inbox: contact_inbox, contact: contact_inbox.contact)

    post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
         params: { content: 'Hello', to_emails: 'someone@example.com' },
         headers: agent.create_new_auth_token,
         as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['error']).to eq(I18n.t('errors.account.email_limit_exceeded'))
    expect(conversation.messages.outgoing).to be_empty
  end

  it 'rejects a new conversation with an email once the daily limit is reached' do
    expect do
      post "/api/v1/accounts/#{account.id}/conversations",
           params: { source_id: contact_inbox.source_id, message: { content: 'Hello' } },
           headers: agent.create_new_auth_token,
           as: :json
    end.not_to change(Conversation, :count)

    expect(response).to have_http_status(:too_many_requests)
    expect(response.parsed_body['error']).to eq(I18n.t('errors.account.email_limit_exceeded'))
  end
end
