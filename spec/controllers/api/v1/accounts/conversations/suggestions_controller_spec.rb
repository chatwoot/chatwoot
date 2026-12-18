require 'rails_helper'

RSpec.describe 'Conversation Suggestions API', type: :request do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:suggestions) { [{ id: 1, short_code: 'refund' }] }
  let(:service) { instance_double(Captain::CannedResponseSuggestionService, perform: suggestions) }

  describe 'GET /api/v1/accounts/{account.id}/conversations/<id>/suggestions/canned_responses' do
    def request_suggestions(user)
      get canned_responses_api_v1_account_conversation_suggestions_url(account_id: account.id, conversation_id: conversation.display_id),
          headers: user&.create_new_auth_token,
          as: :json
    end

    before do
      account.enable_features!('captain_classifier')
      allow(Captain::CannedResponseSuggestionService).to receive(:new).and_return(service)
    end

    it 'returns unauthorized without a signed-in user' do
      request_suggestions(nil)

      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns the suggested canned responses for an agent of the inbox' do
      create(:inbox_member, inbox: conversation.inbox, user: agent)

      request_suggestions(agent)

      expect(response).to have_http_status(:success)
      expect(response.parsed_body).to eq('canned_responses' => [{ 'id' => 1, 'short_code' => 'refund' }])
      expect(Captain::CannedResponseSuggestionService).to have_received(:new).with(account: account, conversation: conversation, user: agent)
    end

    it 'returns unauthorized for an agent who cannot open the conversation' do
      request_suggestions(agent)

      expect(response).to have_http_status(:unauthorized)
      expect(Captain::CannedResponseSuggestionService).not_to have_received(:new)
    end

    it 'returns unauthorized when the feature is off' do
      account.disable_features!('captain_classifier')
      create(:inbox_member, inbox: conversation.inbox, user: agent)

      request_suggestions(agent)

      expect(response).to have_http_status(:unauthorized)
      expect(Captain::CannedResponseSuggestionService).not_to have_received(:new)
    end

    it 'returns not found for a conversation that is not in the account' do
      other_conversation = create(:conversation, display_id: 9_999)

      get canned_responses_api_v1_account_conversation_suggestions_url(account_id: account.id, conversation_id: other_conversation.display_id),
          headers: agent.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:not_found)
    end
  end
end
