require 'rails_helper'

RSpec.describe 'Mobile app current conversation', type: :request do
  let(:account) { create(:account) }
  let(:channel) { Channel::MobileApp.create!(account: account) }
  let(:inbox) { create(:inbox, account: account, channel: channel) }
  let(:contact) { create(:contact, account: account) }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox) }
  let(:token) { Widget::TokenService.new(payload: { source_id: contact_inbox.source_id, inbox_id: inbox.id }).generate_token }
  let(:headers) { { 'X-Auth-Token' => token } }
  let(:params) { { sdk_app_id: inbox.sdk_app.app_id } }

  def create_thread
    create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox)
  end

  it 'returns no conversation before the first message' do
    get api_v1_widget_conversations_url, params: params, headers: headers
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq({})
  end

  it 'returns the current conversation and ignores selection of an older conversation' do
    older = create_thread
    current = create_thread
    get api_v1_widget_conversations_url, params: params.merge(conversation_id: older.display_id), headers: headers
    expect(response.parsed_body).to include('id' => current.display_id, 'inbox_id' => inbox.id)
  end

  it 'reuses the current conversation for subsequent messages' do
    current = create_thread
    expect do
      post api_v1_widget_messages_url, params: params.merge(message: { content: 'Another question' }), headers: headers, as: :json
    end.not_to change(Conversation, :count)
    expect(response).to have_http_status(:success)
    expect(response.parsed_body['conversation_id']).to eq(current.display_id)
  end

  it 'clears the unread indicator after marking the current conversation read' do
    current = create_thread
    create(:message, account: account, inbox: inbox, conversation: current, message_type: :outgoing, private: false)
    get api_v1_widget_conversations_url, params: params, headers: headers
    expect(response.parsed_body['unread_count']).to eq(1)
    post update_last_seen_api_v1_widget_conversations_url, params: params, headers: headers
    get api_v1_widget_conversations_url, params: params, headers: headers
    expect(response.parsed_body['unread_count']).to eq(0)
  end

  it 'rejects replies to resolved conversations when the inbox disables them' do
    current = create_thread
    current.resolved!
    inbox.update!(allow_messages_after_resolved: false)
    post api_v1_widget_messages_url, params: params.merge(message: { content: 'Another question' }), headers: headers, as: :json
    expect(response).to have_http_status(:forbidden)
  end
end
