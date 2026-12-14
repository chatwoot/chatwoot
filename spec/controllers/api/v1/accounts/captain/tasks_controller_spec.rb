require 'rails_helper'

RSpec.describe 'Captain task conversation access', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, account: account) }
  let(:params) { { conversation_display_id: conversation.display_id, content: 'Draft', operation: 'improve' } }

  {
    summarize: Captain::SummaryService,
    reply_suggestion: Captain::ReplySuggestionService,
    rewrite: Captain::RewriteService,
    follow_up: Captain::FollowUpService
  }.each do |action, service_class|
    context "when calling #{action}" do
      let(:service) { instance_double(service_class, perform: { message: 'Allowed result' }) }

      it 'rejects a hidden conversation before invoking Captain' do
        expect(service_class).not_to receive(:new)
        post "/api/v1/accounts/#{account.id}/captain/tasks/#{action}", params: params, headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'allows an inbox member' do
        create(:inbox_member, inbox: conversation.inbox, user: agent)
        expect(service_class).to receive(:new).and_return(service)
        post "/api/v1/accounts/#{account.id}/captain/tasks/#{action}", params: params, headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['message']).to eq('Allowed result')
      end

      it 'allows an administrator without inbox membership' do
        admin = create(:user, account: account, role: :administrator)
        expect(service_class).to receive(:new).and_return(service)
        post "/api/v1/accounts/#{account.id}/captain/tasks/#{action}", params: params, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:ok)
      end

      it 'rejects a conversation in another account' do
        foreign_conversation = create(:conversation)
        foreign_conversation.update!(display_id: conversation.display_id + 1)
        expect(service_class).not_to receive(:new)
        post "/api/v1/accounts/#{account.id}/captain/tasks/#{action}",
             params: params.merge(conversation_display_id: foreign_conversation.display_id), headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  it 'allows a team member to summarize without inbox membership' do
    team = create(:team, account: account)
    create(:team_member, team: team, user: agent)
    conversation.update!(team: team)
    service = instance_double(Captain::SummaryService, perform: { message: 'Allowed result' })
    expect(Captain::SummaryService).to receive(:new).and_return(service)
    post "/api/v1/accounts/#{account.id}/captain/tasks/summarize", params: params, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
  end

  { rewrite: Captain::RewriteService, follow_up: Captain::FollowUpService }.each do |action, service_class|
    it "allows #{action} without an optional conversation" do
      service = instance_double(service_class, perform: { message: 'Allowed result' })
      expect(service_class).to receive(:new).and_return(service)
      post "/api/v1/accounts/#{account.id}/captain/tasks/#{action}",
           params: { content: 'Draft', operation: 'professional' }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
    end

    it "tells #{action} when the draft is a private note" do
      create(:inbox_member, inbox: conversation.inbox, user: agent)
      service = instance_double(service_class, perform: { message: 'Allowed result' })
      expect(service_class).to receive(:new).with(hash_including(private_note: true)).and_return(service)
      post "/api/v1/accounts/#{account.id}/captain/tasks/#{action}",
           params: params.merge(private_note: true), headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
    end
  end

  it 'returns a reply suggestion that needs no reply as a success with an empty string message and its reason' do
    create(:inbox_member, inbox: conversation.inbox, user: agent)
    service = instance_double(Captain::ReplySuggestionService, perform: { message: '', no_reply_reason: 'You already answered.' })
    allow(Captain::ReplySuggestionService).to receive(:new).and_return(service)
    post "/api/v1/accounts/#{account.id}/captain/tasks/reply_suggestion", params: params, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq('message' => '', 'no_reply_reason' => 'You already answered.')
  end

  it 'returns note_for_agent separately when present on a reply suggestion' do
    create(:inbox_member, inbox: conversation.inbox, user: agent)
    service = instance_double(
      Captain::ReplySuggestionService,
      perform: { message: 'Happy to help!', note_for_agent: 'Verify the refund status first.' }
    )
    allow(Captain::ReplySuggestionService).to receive(:new).and_return(service)
    post "/api/v1/accounts/#{account.id}/captain/tasks/reply_suggestion", params: params, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq('message' => 'Happy to help!', 'note_for_agent' => 'Verify the refund status first.')
  end

  describe 'reply_suggestion with the agent-draft flag' do
    before { create(:inbox_member, inbox: conversation.inbox, user: agent) }

    it 'queues the draft and answers with a request ID when the client opts into async' do
      account.enable_features!(Captain::ReplySuggestionService::AGENT_REPLY_FEATURE)
      expect(Captain::ReplySuggestionService).not_to receive(:new)

      expect do
        post "/api/v1/accounts/#{account.id}/captain/tasks/reply_suggestion",
             params: params.merge(async: true), headers: agent.create_new_auth_token, as: :json
      end.to have_enqueued_job(Captain::ReplySuggestionJob).with(
        account: account, user: agent, conversation_display_id: conversation.display_id, request_id: kind_of(String),
        draft_customer_message_id: nil
      )
      expect(response).to have_http_status(:accepted)
      expect(response.parsed_body['request_id']).to be_present
    end

    it 'drafts in the request with the legacy prompt when the client does not opt into async even with the flag on' do
      account.enable_features!(Captain::ReplySuggestionService::AGENT_REPLY_FEATURE)
      service = instance_double(Captain::ReplySuggestionService, perform: { message: 'Sync draft' })
      expect(Captain::ReplySuggestionService).to receive(:new).with(
        account: account, conversation_display_id: conversation.display_id, user: agent, agent_reply: false
      ).and_return(service)

      expect do
        post "/api/v1/accounts/#{account.id}/captain/tasks/reply_suggestion", params: params, headers: agent.create_new_auth_token, as: :json
      end.not_to have_enqueued_job(Captain::ReplySuggestionJob)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['message']).to eq('Sync draft')
    end

    it 'drafts in the request when the flag is off even if async is requested' do
      service = instance_double(Captain::ReplySuggestionService, perform: { message: 'Draft' })
      allow(Captain::ReplySuggestionService).to receive(:new).and_return(service)

      expect do
        post "/api/v1/accounts/#{account.id}/captain/tasks/reply_suggestion",
             params: params.merge(async: true), headers: agent.create_new_auth_token, as: :json
      end.not_to have_enqueued_job(Captain::ReplySuggestionJob)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['message']).to eq('Draft')
    end
  end

  describe 'reply_draft' do
    let(:store) { Captain::ReplyDraftStore.new(conversation: conversation, user: agent) }

    before { create(:inbox_member, inbox: conversation.inbox, user: agent) }

    def request_draft
      post "/api/v1/accounts/#{account.id}/captain/tasks/reply_draft", params: params, headers: agent.create_new_auth_token, as: :json
    end

    context 'when the agent-draft flag is on' do
      before { account.enable_features!(Captain::ReplySuggestionService::AGENT_REPLY_FEATURE) }

      it 'starts a draft for the latest customer message and answers with a request ID' do
        customer_message = create(:message, conversation: conversation, account: account, message_type: :incoming)

        expect { request_draft }.to have_enqueued_job(Captain::ReplySuggestionJob).with(
          account: account, user: agent, conversation_display_id: conversation.display_id, request_id: kind_of(String),
          draft_customer_message_id: customer_message.id
        )
        expect(response).to have_http_status(:accepted)
        expect(response.parsed_body['request_id']).to be_present
      end

      it 'answers with the same request ID while that draft is still being written' do
        create(:message, conversation: conversation, account: account, message_type: :incoming)
        request_draft
        first_request_id = response.parsed_body['request_id']

        expect { request_draft }.not_to have_enqueued_job(Captain::ReplySuggestionJob)
        expect(response).to have_http_status(:accepted)
        expect(response.parsed_body['request_id']).to eq(first_request_id)
      end

      it 'does not offer a draft the agent already used or dismissed' do
        customer_message = create(:message, conversation: conversation, account: account, message_type: :incoming)
        store.write(customer_message.id, { message: 'Stored draft' })

        post "/api/v1/accounts/#{account.id}/captain/tasks/dismiss_reply_draft",
             params: params.merge(customer_message_id: customer_message.id), headers: agent.create_new_auth_token, as: :json
        expect(response).to have_http_status(:ok)

        expect { request_draft }.not_to have_enqueued_job(Captain::ReplySuggestionJob)
        expect(response.parsed_body['message']).to be_nil
      end

      it 'rejects a dismissal for a message outside the conversation' do
        other_message = create(:message, account: account, message_type: :incoming)

        post "/api/v1/accounts/#{account.id}/captain/tasks/dismiss_reply_draft",
             params: params.merge(customer_message_id: other_message.id), headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:not_found)
      end

      it 'returns the stored draft without writing it again' do
        customer_message = create(:message, conversation: conversation, account: account, message_type: :incoming)
        store.write(customer_message.id, { message: 'Stored draft', note_for_agent: 'Check the plan first.' })

        expect { request_draft }.not_to have_enqueued_job(Captain::ReplySuggestionJob)
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to include('message' => 'Stored draft', 'note_for_agent' => 'Check the plan first.')
      end

      it 'starts a new draft when the customer has written since the stored one' do
        earlier_message = create(:message, conversation: conversation, account: account, message_type: :incoming)
        store.write(earlier_message.id, { message: 'Stale draft' })
        create(:message, conversation: conversation, account: account, message_type: :incoming)

        expect { request_draft }.to have_enqueued_job(Captain::ReplySuggestionJob)
        expect(response).to have_http_status(:accepted)
      end

      it 'does not draft when an agent wrote the latest message' do
        create(:message, conversation: conversation, account: account, message_type: :incoming)
        create(:message, conversation: conversation, account: account, message_type: :outgoing)

        expect { request_draft }.not_to have_enqueued_job(Captain::ReplySuggestionJob)
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['message']).to be_nil
      end

      it 'does not draft for a conversation that is not open' do
        create(:message, conversation: conversation, account: account, message_type: :incoming)
        conversation.update!(status: :resolved)

        expect { request_draft }.not_to have_enqueued_job(Captain::ReplySuggestionJob)
        expect(response.parsed_body['message']).to be_nil
      end
    end

    it 'does not draft when the agent-draft flag is off' do
      create(:message, conversation: conversation, account: account, message_type: :incoming)

      expect { request_draft }.not_to have_enqueued_job(Captain::ReplySuggestionJob)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['message']).to be_nil
    end
  end
end
