require 'rails_helper'

RSpec.describe 'Public Inbox Contact Conversation Messages API', type: :request do
  let!(:api_channel) { create(:channel_api) }
  let!(:contact) { create(:contact, phone_number: '+324234324', email: 'dfsadf@sfsda.com') }
  let!(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: api_channel.inbox) }
  let!(:conversation)  { create(:conversation, contact: contact, contact_inbox: contact_inbox) }

  describe 'GET /public/api/v1/inboxes/{identifier}/contact/{source_id}/conversations/{conversation_id}/messages' do
    it 'return the messages for that conversation' do
      2.times.each { create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation) }

      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/#{conversation.display_id}/messages"

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data.length).to eq 2
    end

    it 'renders an agent message and an attachment message in the documented shape' do
      agent = create(:user, account: conversation.account)
      agent.avatar.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      agent_message = create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation,
                                       message_type: :outgoing, sender: agent)
      create(:message, :with_attachment, account: conversation.account, inbox: conversation.inbox, conversation: conversation)

      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/#{conversation.display_id}/messages"

      expect(response).to conform_schema(200)
      sender = response.parsed_body.find { |message| message['id'] == agent_message.id }['sender']
      expect(sender).to include('id' => agent.id, 'name' => agent.name, 'type' => 'user', 'availability_status' => nil)
      expect(sender['thumbnail']).to be_present
      expect(sender['thumbnail']).to eq(agent.avatar_url)
    end

    it 'does not return messages from a conversation in another inbox even when both share the same contact' do
      other_channel = create(:channel_api, account: conversation.account)
      other_contact_inbox = create(:contact_inbox, contact: contact, inbox: other_channel.inbox)
      foreign_conversation = create(:conversation, contact: contact, account: conversation.account,
                                                   inbox: other_channel.inbox, contact_inbox: other_contact_inbox)
      create(:message, account: foreign_conversation.account, inbox: foreign_conversation.inbox, conversation: foreign_conversation)

      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/" \
          "#{foreign_conversation.display_id}/messages"

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST /public/api/v1/inboxes/{identifier}/contact/{source_id}/conversations/{conversation_id}/messages' do
    it 'creates a message in the conversation' do
      post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/#{conversation.display_id}/messages",
           params: { content: 'hello' }

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data['content']).to eq('hello')
    end

    it 'does not create the message' do
      content = "#{'h' * 150 * 1000}a"
      post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/#{conversation.display_id}/messages",
           params: { content: content }

      expect(response).to have_http_status(:unprocessable_entity)

      json_response = response.parsed_body

      expect(json_response['message']).to eq('Content is too long (maximum is 150000 characters)')
    end

    it 'creates attachment message in conversation' do
      file = fixture_file_upload(Rails.root.join('spec/assets/avatar.png'), 'image/png')
      post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/#{conversation.display_id}/messages",
           params: { content: 'hello', attachments: [file] }

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data['content']).to eq('hello')

      expect(conversation.messages.last.attachments.first.file.present?).to be(true)
      expect(conversation.messages.last.attachments.first.file_type).to eq('image')
    end
  end

  describe 'PATCH /public/api/v1/inboxes/{identifier}/contact/{source_id}/conversations/{conversation_id}/messages/{id}' do
    it 'updates a message in the conversation' do
      message = create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation,
                                 message_type: :outgoing, content_type: 'input_select', content_attributes: { items: [{ title: 'test' }] })
      patch "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/" \
            "#{conversation.display_id}/messages/#{message.id}",
            params: { submitted_values: [{ title: 'test' }] }

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data['content_attributes']['submitted_values'].first['title']).to eq 'test'
    end

    it 'does not update or return a message that does not ask for input', :aggregate_failures do
      messages = [
        create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, message_type: :outgoing),
        create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, message_type: :outgoing,
                         private: true, content: 'internal note'),
        create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, message_type: :outgoing,
                         private: true, content_type: 'input_select', content_attributes: { items: [{ title: 'test' }] }),
        create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, message_type: :activity,
                         content_type: 'input_select', content_attributes: { items: [{ title: 'test' }] }),
        create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, message_type: :incoming,
                         sender: contact, content_type: 'input_select', content_attributes: { items: [{ title: 'test' }] })
      ]

      messages.each do |message|
        patch "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/" \
              "#{conversation.display_id}/messages/#{message.id}",
              params: { submitted_values: [{ title: 'test' }] }

        expect(response).to have_http_status(:not_found)
        expect(response.body).not_to include('internal note')
        expect(message.reload.submitted_values).to be_nil
      end
    end

    it 'updates CSAT survey response for the conversation' do
      message = create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation,
                                 content_type: 'input_csat', message_type: :template)
      # since csat survey is created in async job, we are mocking the creation.
      create(:csat_survey_response, conversation: conversation, message: message, rating: 4, feedback_message: 'amazing experience')

      patch "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/" \
            "#{conversation.display_id}/messages/#{message.id}",
            params: { submitted_values: { csat_survey_response: { rating: 4, feedback_message: 'amazing experience' } } },
            as: :json

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data['content_attributes']['submitted_values']['csat_survey_response']['feedback_message']).to eq 'amazing experience'
      expect(data['content_attributes']['submitted_values']['csat_survey_response']['rating']).to eq 4
    end

    it 'rejects a CSAT update without a rating and keeps the stored response' do
      message = create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, content_type: 'input_csat',
                                 content_attributes: { submitted_values: { csat_survey_response: { rating: 5, feedback_message: 'original' } } })
      csat_survey_response = create(:csat_survey_response, conversation: conversation, message: message, rating: 5, feedback_message: 'original')

      patch "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/" \
            "#{conversation.display_id}/messages/#{message.id}",
            params: { submitted_values: { csat_survey_response: { feedback_message: 'replacement' } } },
            as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(message.reload.submitted_values['csat_survey_response']['feedback_message']).to eq 'original'
      expect(csat_survey_response.reload.feedback_message).to eq 'original'
    end

    it 'rejects a submission at the configured deadline without saving it' do
      conversation.inbox.update!(csat_config: { response_window_days: 2 })
      message = create(:message, conversation: conversation, content_type: 'input_csat', message_type: :template,
                                 created_at: Time.current.change(usec: 0))

      travel_to(message.created_at + 48.hours) do
        patch "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/" \
              "#{conversation.display_id}/messages/#{message.id}",
              params: { submitted_values: { csat_survey_response: { rating: 4 } } }, as: :json
      end

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq('You cannot update the CSAT survey after 2 days')
      expect(message.reload.submitted_values).to be_nil
    end

    it 'returns update error if CSAT message sent more than 14 days' do
      message = create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation,
                                 content_type: 'input_csat', message_type: :template,
                                 created_at: 15.days.ago)
      # since csat survey is created in async job, we are mocking the creation.
      create(:csat_survey_response, conversation: conversation, message: message, rating: 4, feedback_message: 'amazing experience')

      patch "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/" \
            "#{conversation.display_id}/messages/#{message.id}",
            params: { submitted_values: { csat_survey_response: { rating: 4, feedback_message: 'amazing experience' } } },
            as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  context 'when the inbox requires HMAC' do
    let(:contact) { create(:contact, account: api_channel.account, email: 'contact@example.com', identifier: 'contact-identifier') }
    let(:messages_path) do
      "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/#{conversation.display_id}/messages"
    end

    before { api_channel.update!(hmac_mandatory: true) }

    it 'does not return messages without a valid identifier hash' do
      create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation)

      get messages_path

      expect(response).to have_http_status(:unauthorized)
    end

    it 'does not create a message without a valid identifier hash' do
      expect do
        post messages_path, params: { content: 'hello', identifier_hash: 'invalid' }
      end.not_to change(Message, :count)

      expect(response).to have_http_status(:unauthorized)
    end

    it 'creates a message with the identifier hash of the contact' do
      identifier_hash = OpenSSL::HMAC.hexdigest('sha256', api_channel.hmac_token, contact.identifier)

      post messages_path, params: { content: 'hello', identifier: contact.identifier, identifier_hash: identifier_hash }

      expect(response).to have_http_status(:success)
      expect(conversation.messages.incoming.last.content).to eq('hello')
    end
  end
end
