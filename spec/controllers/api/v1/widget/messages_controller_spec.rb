require 'rails_helper'

RSpec.describe '/api/v1/widget/messages', type: :request do
  let(:account) { create(:account) }
  let(:web_widget) { create(:channel_widget, account: account) }
  let(:contact) { create(:contact, account: account, email: nil) }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: web_widget.inbox) }
  let(:conversation) { create(:conversation, contact: contact, account: account, inbox: web_widget.inbox, contact_inbox: contact_inbox) }
  let(:payload) { { source_id: contact_inbox.source_id, inbox_id: web_widget.inbox.id } }
  let(:token) { Widget::TokenService.new(payload: payload).generate_token }

  before do |example|
    2.times.each { create(:message, account: account, inbox: web_widget.inbox, conversation: conversation) } unless example.metadata[:skip_before]
  end

  describe 'GET /api/v1/widget/messages' do
    context 'when get request is made' do
      it 'returns messages in conversation' do
        get api_v1_widget_messages_url,
            params: { website_token: web_widget.website_token },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        # 2 messages created + 2 messages by the email hook
        expect(json_response['payload'].length).to eq(4)
        expect(json_response['meta']).not_to be_empty
      end

      it 'returns only the type for a contact sender' do
        contact.update!(email: 'stored@example.com', phone_number: '+15555550100')
        create(:message, account: account, inbox: web_widget.inbox, conversation: conversation, message_type: :incoming, sender: contact)

        get api_v1_widget_messages_url,
            params: { website_token: web_widget.website_token },
            headers: { 'X-Auth-Token' => token },
            as: :json

        senders = response.parsed_body['payload'].pluck('sender').compact
        contact_senders = senders.select { |sender| sender['type'] == 'contact' }
        expect(contact_senders).to be_present
        expect(contact_senders).to all(eq('type' => 'contact'))
      end

      it 'keeps the agent details for an agent sender' do
        agent = create(:user, account: account)
        agent.avatar.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
        agent_message = create(:message, account: account, inbox: web_widget.inbox, conversation: conversation,
                                         message_type: :outgoing, sender: agent)

        get api_v1_widget_messages_url,
            params: { website_token: web_widget.website_token },
            headers: { 'X-Auth-Token' => token },
            as: :json

        sender = response.parsed_body['payload'].find { |message| message['id'] == agent_message.id }['sender']
        expect(sender).to include('id' => agent.id, 'name' => agent.name, 'type' => 'user', 'availability_status' => nil)
        expect(sender['thumbnail']).to be_present
        expect(sender['thumbnail']).to eq(agent.avatar_url)
      end

      it 'returns empty messages', :skip_before do
        get api_v1_widget_messages_url,
            params: { website_token: web_widget.website_token },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['payload'].length).to eq(0)
      end
    end
  end

  describe 'POST /api/v1/widget/messages' do
    context 'when the conversation is resolved and the inbox does not allow messages after resolved' do
      before do
        web_widget.inbox.update!(allow_messages_after_resolved: false)
        conversation.resolved!
      end

      it 'rejects the message and does not create a new conversation' do
        expect do
          post api_v1_widget_messages_url,
               params: { website_token: web_widget.website_token, message: { content: 'hello world' } },
               headers: { 'X-Auth-Token' => token },
               as: :json
        end.to not_change(Conversation, :count).and not_change(Message, :count)

        expect(response).to have_http_status(:forbidden)
        expect(response.parsed_body['error']).to eq(I18n.t('errors.conversations.resolved'))
      end

      it 'accepts the message when the inbox allows messages after resolved' do
        web_widget.inbox.update!(allow_messages_after_resolved: true)

        expect do
          post api_v1_widget_messages_url,
               params: { website_token: web_widget.website_token, message: { content: 'hello world' } },
               headers: { 'X-Auth-Token' => token },
               as: :json
        end.not_to change(Conversation, :count)

        expect(response).to have_http_status(:success)
        expect(conversation.reload.messages.last.content).to eq('hello world')
      end
    end

    context 'when post request is made' do
      it 'creates message in conversation' do
        conversation.destroy! # Test all params
        message_params = { content: 'hello world', timestamp: Time.current }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['content']).to eq(message_params[:content])
      end

      it 'strips HTML from incoming content before persist' do
        post api_v1_widget_messages_url,
             params: {
               website_token: web_widget.website_token,
               message: { content: '<img src=x onerror=alert(1)>hello **there**' }
             },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['content']).to eq('hello **there**')
        expect(conversation.reload.messages.incoming.last.content).to eq('hello **there**')
      end

      it 'rejects HTML-only content that sanitizes to blank' do
        expect do
          post api_v1_widget_messages_url,
               params: {
                 website_token: web_widget.website_token,
                 message: { content: '<img src=x onerror=alert(1)>' }
               },
               headers: { 'X-Auth-Token' => token },
               as: :json
        end.not_to change(conversation.messages, :count)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['message']).to eq("Content can't be blank")
      end

      it 'keeps an attachment when the caption sanitizes to blank' do
        file = fixture_file_upload(Rails.root.join('spec/assets/avatar.png'), 'image/png')
        post api_v1_widget_messages_url,
             params: {
               website_token: web_widget.website_token,
               message: { content: '<img src=x onerror=alert(1)>', attachments: [file] }
             },
             headers: { 'X-Auth-Token' => token }

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['content']).to eq('')
        expect(conversation.messages.last.attachments.first.file.present?).to be(true)
      end

      it 'creates conversation with custom_attributes when first message is sent' do
        conversation.destroy!
        message_params = { content: 'hello world', timestamp: Time.current }
        custom_attributes = { plan: 'enterprise', source: 'website' }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params, custom_attributes: custom_attributes },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        new_conversation = contact.conversations.last
        expect(new_conversation.custom_attributes).to include('plan' => 'enterprise', 'source' => 'website')
      end

      it 'creates conversation with labels when first message is sent' do
        conversation.destroy!
        label = create(:label, title: 'vip', account: account)
        message_params = { content: 'hello world', timestamp: Time.current }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params, labels: [label.title] },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        new_conversation = contact.conversations.last
        expect(new_conversation.label_list).to include('vip')
      end

      it 'ignores invalid labels when creating conversation with first message' do
        conversation.destroy!
        create(:label, title: 'valid-label', account: account)
        message_params = { content: 'hello world', timestamp: Time.current }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params, labels: %w[valid-label nonexistent] },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        new_conversation = contact.conversations.last
        expect(new_conversation.label_list).to include('valid-label')
        expect(new_conversation.label_list).not_to include('nonexistent')
      end

      it 'does not apply labels or custom_attributes when conversation already exists' do
        create(:label, title: 'vip', account: account)
        message_params = { content: 'hello world', timestamp: Time.current }
        custom_attributes = { plan: 'enterprise' }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params,
                       custom_attributes: custom_attributes, labels: ['vip'] },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        conversation.reload
        expect(conversation.custom_attributes).not_to include('plan' => 'enterprise')
        expect(conversation.label_list).not_to include('vip')
      end

      it 'does not create the message' do
        conversation.destroy! # Test all params
        message_params = { content: "#{'h' * 150 * 1000}a", timestamp: Time.current }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)

        json_response = response.parsed_body

        expect(json_response['message']).to eq('Content is too long (maximum is 150000 characters)')
      end

      it 'creates message in conversation with a valid reply to' do
        message_params = { content: 'hello world reply', timestamp: Time.current, reply_to: conversation.messages.first.id }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['content']).to eq(message_params[:content])
        expect(json_response['content_attributes']['in_reply_to']).to eq(conversation.messages.first.id)
        # check nil for external id since this is a web widget conversation
        expect(json_response['content_attributes']['in_reply_to_external_id']).to be_nil
      end

      it 'creates message in conversation with an in-valid reply to' do
        message_params = { content: 'hello world reply', timestamp: Time.current, reply_to: conversation.messages.first.id + 300 }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['content']).to eq(message_params[:content])
        expect(json_response['content_attributes']['in_reply_to']).to be_nil
        expect(json_response['content_attributes']['in_reply_to_external_id']).to be_nil
      end

      it 'creates attachment message in conversation' do
        file = fixture_file_upload(Rails.root.join('spec/assets/avatar.png'), 'image/png')
        message_params = { content: 'hello world', timestamp: Time.current, attachments: [file] }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params },
             headers: { 'X-Auth-Token' => token }

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['content']).to eq(message_params[:content])

        expect(conversation.messages.last.attachments.first.file.present?).to be(true)
        expect(conversation.messages.last.attachments.first.file_type).to eq('image')
      end

      it 'creates attachment message from an unattached signed blob id' do
        blob = get_blob_for('spec/assets/avatar.png', 'image/png')
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: { content: 'hello world', attachments: [blob.signed_id] } },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        expect(conversation.messages.last.attachments.first.file.blob).to eq(blob)
      end

      it 'rejects a signed blob id attached in another account' do
        blob = get_blob_for('spec/assets/avatar.png', 'image/png')
        other_account = create(:account)
        create(:message, account: other_account).attachments.create!(account: other_account, file_type: :image, file: blob)

        expect do
          post api_v1_widget_messages_url,
               params: { website_token: web_widget.website_token, message: { content: 'hello world', attachments: [blob.signed_id] } },
               headers: { 'X-Auth-Token' => token },
               as: :json
        end.not_to change(Attachment, :count)

        expect(response).to have_http_status(:unprocessable_entity)
      end

      it 'does not reopen conversation when conversation is muted' do
        conversation.mute!

        message_params = { content: 'hello world', timestamp: Time.current }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        expect(conversation.reload.resolved?).to be(true)
      end

      it 'does not create resolved activity messages when snoozed conversation is opened' do
        conversation.snoozed!

        message_params = { content: 'hello world', timestamp: Time.current }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(Conversations::ActivityMessageJob).not_to have_been_enqueued.at_least(:once).with(
          conversation,
          {
            account_id: conversation.account_id,
            inbox_id: conversation.inbox_id,
            message_type: :activity,
            content: "Conversation was resolved by #{contact.name}",
            content_attributes: { activity: { type: 'conversation_status_changed', status: 'resolved' } }
          }
        )
        expect(response).to have_http_status(:success)
        expect(conversation.reload.open?).to be(true)
      end
    end

    context 'when the sender is the contact' do
      it 'returns only the type' do
        contact.update!(email: 'stored@example.com', phone_number: '+15555550100')

        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: { content: 'hello world', timestamp: Time.current } },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['sender']).to eq('type' => 'contact')
      end
    end
  end

  describe 'PUT /api/v1/widget/messages' do
    context 'when put request submits a CSAT rating' do
      let(:sent_at) { Time.zone.local(2026, 11, 1, 23, 0, 0) }
      let(:csat_message) do
        create(:message, content_type: 'input_csat', message_type: :template, account: account, inbox: web_widget.inbox,
                         conversation: conversation, created_at: sent_at)
      end
      let(:csat_params) do
        {
          website_token: web_widget.website_token,
          message: { submitted_values: { csat_survey_response: { rating: 5, feedback_message: 'great' } } }
        }
      end

      def submit_csat_rating
        put api_v1_widget_message_url(csat_message.id), params: csat_params, headers: { 'X-Auth-Token' => token }, as: :json
      end

      it 'records the rating on the last day of the response window' do
        travel_to(sent_at + 14.days - 1.second) { submit_csat_rating }

        expect(response).to have_http_status(:success)
        expect(csat_message.reload.content_attributes.dig('submitted_values', 'csat_survey_response', 'rating')).to eq(5)
      end

      it 'uses the configured response window and leaves the existing rating unchanged after expiry' do
        csat_message.inbox.update!(csat_config: { response_window_days: 1 })
        csat_message.update!(submitted_values: { csat_survey_response: { rating: 2 } })

        travel_to(sent_at + 24.hours) { submit_csat_rating }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body).to eq(
          'error' => 'You cannot update the CSAT survey after 1 day',
          'error_code' => 'csat_survey_expired'
        )
        expect(csat_message.reload.content_attributes.dig('submitted_values', 'csat_survey_response', 'rating')).to eq(2)
      end

      it 'rejects the rating once the response window has passed' do
        travel_to(sent_at.to_date + 15.days) { submit_csat_rating }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body).to eq(
          'error' => 'You cannot update the CSAT survey after 14 days',
          'error_code' => 'csat_survey_expired'
        )
        expect(csat_message.reload.content_attributes['submitted_values']).to be_nil
      end

      it 'returns the query timeout error without marking a valid survey as expired' do
        csat_message
        allow(Message).to receive(:where).and_call_original
        allow(Message).to receive(:where).with(conversation_id: a_kind_of(ActiveRecord::Relation))
                                         .and_raise(ActiveRecord::QueryCanceled)

        travel_to(sent_at + 14.days - 1.second) { submit_csat_rating }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body).to eq('error' => I18n.t('errors.database.query_canceled'))
      end

      it 'keeps the existing rating when a change arrives after the response window' do
        csat_message.update!(submitted_values: { csat_survey_response: { rating: 2, feedback_message: 'slow' } })

        travel_to(sent_at.to_date + 15.days) { submit_csat_rating }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(csat_message.reload.content_attributes.dig('submitted_values', 'csat_survey_response', 'rating')).to eq(2)
      end

      it 'updates an existing rating within the response window' do
        csat_message.update!(submitted_values: { csat_survey_response: { rating: 2, feedback_message: 'slow' } })

        travel_to(sent_at + 1.day) { submit_csat_rating }

        expect(response).to have_http_status(:success)
        expect(csat_message.reload.content_attributes.dig('submitted_values', 'csat_survey_response', 'rating')).to eq(5)
      end
    end

    context 'when put request submits a selected option' do
      it 'records the selection on the bot message' do
        message = create(:message, message_type: :outgoing, content_type: 'input_select', account: account,
                                   inbox: web_widget.inbox, conversation: conversation,
                                   content_attributes: { items: [{ title: 'Sales', value: 'sales' }] })

        put api_v1_widget_message_url(message.id),
            params: { website_token: web_widget.website_token, message: { submitted_values: [{ title: 'Sales', value: 'sales' }] } },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
        expect(message.reload.submitted_values.first['value']).to eq('sales')
      end
    end

    context 'when put request targets a message that does not ask for input' do
      let(:submitted_params) do
        { website_token: web_widget.website_token, message: { submitted_values: [{ name: 'note', title: 'note', value: 'changed' }] } }
      end

      it 'does not update the message', :aggregate_failures do
        messages = [
          create(:message, message_type: :outgoing, account: account, inbox: web_widget.inbox, conversation: conversation),
          create(:message, message_type: :outgoing, private: true, account: account, inbox: web_widget.inbox, conversation: conversation),
          create(:message, message_type: :outgoing, private: true, content_type: 'input_select', account: account,
                           inbox: web_widget.inbox, conversation: conversation, content_attributes: { items: [{ title: 'Sales' }] }),
          create(:message, message_type: :activity, content_type: 'input_select', account: account, inbox: web_widget.inbox,
                           conversation: conversation, content_attributes: { items: [{ title: 'Sales' }] }),
          create(:message, message_type: :incoming, content_type: 'input_select', sender: contact, account: account,
                           inbox: web_widget.inbox, conversation: conversation, content_attributes: { items: [{ title: 'Sales' }] })
        ]

        messages.each do |message|
          put api_v1_widget_message_url(message.id), params: submitted_params, headers: { 'X-Auth-Token' => token }, as: :json

          expect(response).to have_http_status(:not_found)
          expect(message.reload.submitted_values).to be_nil
        end
      end
    end

    context 'when put request targets a message from another visitor in the same inbox' do
      it 'does not update the foreign message' do
        other_contact = create(:contact, account: account, email: nil)
        other_contact_inbox = create(:contact_inbox, contact: other_contact, inbox: web_widget.inbox)
        other_conversation = create(:conversation, contact: other_contact, account: account,
                                                   inbox: web_widget.inbox, contact_inbox: other_contact_inbox)
        foreign_message = create(:message, content_type: 'input_email', message_type: :template, account: account,
                                           inbox: web_widget.inbox, conversation: other_conversation)
        original_email = foreign_message.submitted_email

        put api_v1_widget_message_url(foreign_message.id),
            params: { website_token: web_widget.website_token, contact: { email: Faker::Internet.email } },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:not_found)
        expect(foreign_message.reload.submitted_email).to eq(original_email)
      end
    end

    context 'when put request is made with non existing email' do
      it 'updates message in conversation and creates a new contact' do
        message = create(:message, content_type: 'input_email', message_type: :template, account: account, inbox: web_widget.inbox,
                                   conversation: conversation)
        email = Faker::Internet.email
        contact_params = { email: email }
        put api_v1_widget_message_url(message.id),
            params: { website_token: web_widget.website_token, contact: contact_params },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
        message.reload
        expect(message.submitted_email).to eq(email)
        expect(message.conversation.contact.email).to eq(email)
        expect(message.conversation.contact.name).to eq(email.split('@')[0])
      end
    end

    context 'when put request is made for a contact with stored details' do
      it 'returns presence flags instead of the stored contact details' do
        contact.update!(phone_number: '+15555550100', custom_attributes: { plan: 'pro' })
        message = create(:message, content_type: 'input_email', message_type: :template, account: account, inbox: web_widget.inbox,
                                   conversation: conversation)

        put api_v1_widget_message_url(message.id),
            params: { website_token: web_widget.website_token, contact: { email: Faker::Internet.email } },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['contact']).to eq('has_email' => true, 'has_name' => true, 'has_phone_number' => true)
      end
    end

    context 'when put request is made with the email of an identified contact' do
      it 'merges the visitor into the identified contact' do
        message = create(:message, content_type: 'input_email', message_type: :template, account: account, inbox: web_widget.inbox,
                                   conversation: conversation)
        identified_contact = create(:contact, account: account, identifier: 'customer-1', email: 'customer@test.com')

        put api_v1_widget_message_url(message.id),
            params: { website_token: web_widget.website_token, contact: { email: 'customer@test.com' } },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
        expect(conversation.reload.contact_id).to eq identified_contact.id
        expect { contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    context 'when put request is made with invalid email' do
      it 'rescues the error' do
        message = create(:message, account: account, content_type: 'input_email', message_type: :template, inbox: web_widget.inbox,
                                   conversation: conversation)
        contact_params = { email: nil }
        put api_v1_widget_message_url(message.id),
            params: { website_token: web_widget.website_token, contact: contact_params },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
      end
    end

    context 'when put request is made with existing email' do
      it 'updates message in conversation and deletes the current contact' do
        message = create(:message, account: account, content_type: 'input_email', message_type: :template, inbox: web_widget.inbox,
                                   conversation: conversation)
        email = Faker::Internet.email
        existing_contact = create(:contact, account: account, email: email, name: 'John Doe')
        contact_params = { email: email }
        put api_v1_widget_message_url(message.id),
            params: { website_token: web_widget.website_token, contact: contact_params },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
        message.reload
        expect(existing_contact.reload.name).to eq('John Doe')
        expect { contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it 'returns the presence flags of the contact it merged into' do
        message = create(:message, account: account, content_type: 'input_email', message_type: :template, inbox: web_widget.inbox,
                                   conversation: conversation)
        create(:contact, account: account, email: 'bob@acme.com', name: 'Bob')

        put api_v1_widget_message_url(message.id),
            params: { website_token: web_widget.website_token, contact: { email: 'bob@acme.com' } },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['contact']['has_email']).to be true
      end

      it 'ignores the casing of email, updates message in conversation and deletes the current contact' do
        message = create(:message, content_type: 'input_email', message_type: :template, account: account, inbox: web_widget.inbox,
                                   conversation: conversation)
        email = Faker::Internet.email
        create(:contact, account: account, email: email)
        contact_params = { email: email.upcase }
        put api_v1_widget_message_url(message.id),
            params: { website_token: web_widget.website_token, contact: contact_params },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
        message.reload
        expect { contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end
  end
end
