require 'rails_helper'

RSpec.describe 'Message Status API', type: :request do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:administrator) { create(:user, account: account, role: :administrator) }
  let!(:sent_message) { create(:message, account: account, conversation: conversation, status: :sent) }
  let!(:read_message) { create(:message, account: account, conversation: conversation, status: :read) }

  before do
    create(:inbox_member, inbox: inbox, user: agent)
  end

  describe 'POST /api/v1/accounts/{account.id}/message_status' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/message_status", params: { ids: [sent_message.id] }, as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an agent' do
      it 'returns the status of each requested message' do
        post "/api/v1/accounts/#{account.id}/message_status",
             params: { ids: [sent_message.id, read_message.id] },
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['messages']).to contain_exactly(
          { 'id' => sent_message.id, 'status' => 'sent' },
          { 'id' => read_message.id, 'status' => 'read' }
        )
      end

      it 'excludes messages from inboxes the agent is not a member of' do
        other_conversation = create(:conversation, account: account, inbox: create(:inbox, account: account))
        other_message = create(:message, account: account, conversation: other_conversation)

        post "/api/v1/accounts/#{account.id}/message_status",
             params: { ids: [sent_message.id, other_message.id] },
             headers: agent.create_new_auth_token,
             as: :json

        expect(response.parsed_body['messages'].pluck('id')).to eq([sent_message.id])
      end

      it 'excludes messages from other accounts' do
        other_account = create(:account)
        other_conversation = create(:conversation, account: other_account, inbox: create(:inbox, account: other_account))
        other_message = create(:message, account: other_account, conversation: other_conversation)

        post "/api/v1/accounts/#{account.id}/message_status",
             params: { ids: [sent_message.id, other_message.id] },
             headers: agent.create_new_auth_token,
             as: :json

        expect(response.parsed_body['messages'].pluck('id')).to eq([sent_message.id])
      end

      it 'returns unprocessable entity when ids are missing' do
        post "/api/v1/accounts/#{account.id}/message_status",
             params: {},
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end

      it 'returns unprocessable entity when more than the maximum number of ids is requested' do
        post "/api/v1/accounts/#{account.id}/message_status",
             params: { ids: (1..101).to_a },
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    context 'when it is an administrator' do
      it 'returns messages from inboxes the administrator is not a member of' do
        other_conversation = create(:conversation, account: account, inbox: create(:inbox, account: account))
        other_message = create(:message, account: account, conversation: other_conversation, status: :delivered)

        post "/api/v1/accounts/#{account.id}/message_status",
             params: { ids: [sent_message.id, other_message.id] },
             headers: administrator.create_new_auth_token,
             as: :json

        expect(response.parsed_body['messages']).to contain_exactly(
          { 'id' => sent_message.id, 'status' => 'sent' },
          { 'id' => other_message.id, 'status' => 'delivered' }
        )
      end
    end
  end
end
