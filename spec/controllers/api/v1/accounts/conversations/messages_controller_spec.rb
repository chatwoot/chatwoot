require 'rails_helper'

RSpec.describe 'Conversation Messages API', type: :request do
  let!(:account) { create(:account) }

  describe 'translating a message with Google' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let(:conversation) { create(:conversation, account: account) }
    let(:message) { create(:message, account: account, conversation: conversation, content: 'Hello') }
    let(:hook) { create(:integrations_hook, :google_translate, account: account) }
    let(:client_class) { Google::Cloud::Translate::V3::TranslationService::Client }
    let(:client) { instance_double(client_class, translate_text: translation) }
    let(:translation) { Google::Cloud::Translate::V3::TranslateTextResponse.new(translations: [{ translated_text: 'Bonjour' }]) }
    let(:path) { translate_api_v1_account_conversation_message_url(account_id: account.id, conversation_id: conversation.display_id, id: message.id) }

    before do
      account.update!(translation_provider: 'google_translate')
      allow(Integrations::GoogleTranslate::CredentialsValidator).to receive(:valid?).and_return(true)
      allow(client_class).to receive(:new).and_return(client)
    end

    it 'translates a message when the hook has a service account key' do
      hook

      post path, params: { target_language: 'fr' }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(message.reload.translations).to eq('fr' => 'Bonjour')
    end

    it 'rejects an unsupported token URL on a stored credential before opening the client' do
      credentials = hook.settings.fetch('credentials').merge('token_uri' => 'https://example.test/token')
      hook.update_columns(settings: hook.settings.merge('credentials' => credentials)) # rubocop:disable Rails/SkipsModelValidations

      post path, params: { target_language: 'fr' }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq(I18n.t('errors.google_translate.invalid_credentials'))
      expect(client_class).not_to have_received(:new)
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/conversations/<id>/messages' do
    let!(:inbox) { create(:inbox, account: account) }
    let!(:conversation) { create(:conversation, inbox: inbox, account: account) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id)

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user with access to conversation' do
      let(:agent) { create(:user, account: account, role: :agent) }

      before do
        create(:inbox_member, inbox: conversation.inbox, user: agent)
      end

      it 'creates a new outgoing message' do
        params = { content: 'test-message', private: true }

        post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
             params: params,
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(response).to conform_schema(200)
        expect(conversation.messages.count).to eq(1)
        expect(conversation.messages.first.content).to eq(params[:content])
      end

      it 'does not create the message' do
        params = { content: "#{'h' * 150 * 1000}a", private: true }

        post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
             params: params,
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)

        json_response = response.parsed_body

        expect(json_response['error']).to eq('Validation failed: Content is too long (maximum is 150000 characters)')
      end

      it 'returns a customer-safe error when the database query is canceled' do
        message_builder = instance_double(Messages::MessageBuilder)
        allow(Messages::MessageBuilder).to receive(:new).and_return(message_builder)
        allow(message_builder).to receive(:perform)
          .and_raise(ActiveRecord::QueryCanceled, 'PG::QueryCanceled: ERROR: canceling statement due to statement timeout')

        post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
             params: { content: 'test-message', private: true },
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq(I18n.t('errors.database.query_canceled'))
        expect(response.parsed_body['error']).not_to include('PG::QueryCanceled')
      end

      it 'creates an outgoing text message with a specific bot sender' do
        agent_bot = create(:agent_bot)
        time_stamp = Time.now.utc.to_s
        params = { content: 'test-message', external_created_at: time_stamp, sender_type: 'AgentBot', sender_id: agent_bot.id }

        post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
             params: params,
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        response_data = response.parsed_body
        expect(response_data['content_attributes']['external_created_at']).to eq time_stamp
        expect(conversation.messages.count).to eq(1)
        expect(conversation.messages.last.sender_id).to eq(agent_bot.id)
        expect(conversation.messages.last.content_type).to eq('text')
      end

      it 'creates a new outgoing message with attachment' do
        file = fixture_file_upload(Rails.root.join('spec/assets/avatar.png'), 'image/png')
        params = { content: 'test-message', attachments: [file] }

        post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
             params: params,
             headers: agent.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(conversation.messages.last.attachments.first.file.present?).to be(true)
        expect(conversation.messages.last.attachments.first.file_type).to eq('image')
      end

      context 'when attachments are passed as signed blob ids' do
        let(:blob) { get_blob_for('spec/assets/avatar.png', 'image/png') }

        def create_message_with_blob
          post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
               params: { content: 'test-message', attachments: [blob.signed_id] },
               headers: agent.create_new_auth_token,
               as: :json
        end

        def attach_blob_to_message_in(target_account)
          message = create(:message, account: target_account)
          message.attachments.create!(account: target_account, file_type: :image, file: blob)
        end

        it 'attaches an unattached blob' do
          create_message_with_blob

          expect(response).to have_http_status(:success)
          expect(conversation.messages.last.attachments.first.file.blob).to eq(blob)
        end

        it 'attaches a blob already used in the same account' do
          attach_blob_to_message_in(account)

          create_message_with_blob

          expect(response).to have_http_status(:success)
          expect(conversation.messages.last.attachments.first.file.blob).to eq(blob)
        end

        it 'rejects a blob attached in another account' do
          attach_blob_to_message_in(create(:account))

          expect { create_message_with_blob }.not_to change(Attachment, :count)
          expect(response).to have_http_status(:unprocessable_entity)
        end
      end

      context 'when forwarding an email' do
        let(:inbox) { create(:channel_email, account: account).inbox }
        let(:forwarded_message) { create(:message, conversation: conversation, account: account, message_type: :incoming) }
        let(:forwarded_attachment) do
          attachment = forwarded_message.attachments.new(account_id: account.id, file_type: :image)
          attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
          attachment.save!
          attachment
        end

        it 'creates the forward with the edited html, recipients and reused attachments' do
          params = {
            content: 'Please handle this',
            to_emails: 'vendor@example.com',
            email_html_content: '<p>Please handle this</p><p>Edited body</p>',
            content_attributes: { forwarded_message_id: forwarded_message.id }.to_json,
            forwarded_attachment_ids: [forwarded_attachment.id]
          }

          post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
               params: params,
               headers: agent.create_new_auth_token

          expect(response).to have_http_status(:success)
          forward = conversation.messages.outgoing.last
          expect(forward.content).to eq('Please handle this')
          expect(forward.content_attributes['forwarded_message_id']).to eq(forwarded_message.id)
          expect(forward.content_attributes['to_emails']).to eq(['vendor@example.com'])
          expect(forward.content_attributes.dig('email', 'html_content', 'reply')).to eq('<p>Please handle this</p><p>Edited body</p>')
          expect(forward.attachments.map { |attachment| attachment.file.blob }).to eq([forwarded_attachment.file.blob])
        end

        it 'rejects a forwarded message that belongs to another conversation' do
          other_message = create(:message, account: account)

          post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
               params: { content: 'Please handle this', content_attributes: { forwarded_message_id: other_message.id } },
               headers: agent.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body['error']).to include('Couldn\'t find Message')
          expect(conversation.messages.outgoing).to be_empty
        end

        it 'rejects a forward without a recipient' do
          post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
               params: { content: 'Please handle this', content_attributes: { forwarded_message_id: forwarded_message.id } },
               headers: agent.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body['error']).to eq('Forwarded emails need a recipient')
          expect(conversation.messages.outgoing).to be_empty
        end
      end

      context 'when message_type is not a message type name' do
        [0, 1, 2, 3, '0', 'unknown'].each do |message_type|
          it "rejects message_type #{message_type.inspect}" do
            post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
                 params: { content: 'test-message', message_type: message_type },
                 headers: agent.create_new_auth_token,
                 as: :json

            expect(response).to have_http_status(:unprocessable_entity)
            expect(response.parsed_body['error']).to eq("Invalid message_type \"#{message_type}\". Use one of: outgoing, incoming.")
            expect(conversation.messages.count).to eq(0)
          end
        end

        it 'still creates an outgoing message when message_type is given by name' do
          post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
               params: { content: 'test-message', message_type: 'outgoing' },
               headers: agent.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:success)
          message = conversation.messages.last
          expect(message.message_type).to eq('outgoing')
          expect(message.sender).to eq(agent)
        end
      end

      context 'when api inbox' do
        let(:api_channel) { create(:channel_api, account: account) }
        let(:api_inbox) { create(:inbox, channel: api_channel, account: account) }
        let(:conversation) { create(:conversation, inbox: api_inbox, account: account) }

        it 'rejects an incoming message when message_type is an integer' do
          post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
               params: { content: 'test-message', message_type: 0 },
               headers: agent.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:unprocessable_entity)
          expect(conversation.messages.count).to eq(0)
        end

        it 'reopens the conversation with new incoming message' do
          create(:message, conversation: conversation, account: account)
          conversation.resolved!

          params = { content: 'test-message', private: false, message_type: 'incoming' }

          post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
               params: params,
               headers: agent.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:success)
          expect(conversation.reload.status).to eq('open')
          expect(Conversations::ActivityMessageJob)
            .to(have_been_enqueued.at_least(:once)
              .with(conversation, { account_id: conversation.account_id, inbox_id: conversation.inbox_id, message_type: :activity,
                                    content: 'System reopened the conversation due to a new incoming message.',
                                    content_attributes: {
                                      activity: {
                                        type: 'conversation_status_changed',
                                        status: 'open'
                                      }
                                    } }))
        end
      end
    end

    context 'when it is an authenticated agent bot' do
      let!(:agent_bot) { create(:agent_bot) }

      it 'creates a new outgoing message' do
        create(:agent_bot_inbox, inbox: inbox, agent_bot: agent_bot)
        params = { content: 'test-message' }

        post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
             params: params,
             headers: { api_access_token: agent_bot.access_token.token },
             as: :json

        expect(response).to have_http_status(:success)
        expect(conversation.messages.count).to eq(1)
        expect(conversation.messages.first.content).to eq(params[:content])
      end

      it 'creates a new outgoing input select message' do
        create(:agent_bot_inbox, inbox: inbox, agent_bot: agent_bot)
        select_item1 = build(:bot_message_select).merge(description: 'First option description')
        select_item2 = build(:bot_message_select)
        params = { content_type: 'input_select', content_attributes: { items: [select_item1, select_item2] } }

        post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
             params: params,
             headers: { api_access_token: agent_bot.access_token.token },
             as: :json

        expect(response).to have_http_status(:success)
        expect(conversation.messages.count).to eq(1)
        expect(conversation.messages.first.content_type).to eq(params[:content_type])
        expect(conversation.messages.first.content).to be_nil
        expect(conversation.messages.first.content_attributes['items'].first['description']).to eq('First option description')
      end

      it 'creates a new outgoing cards message' do
        create(:agent_bot_inbox, inbox: inbox, agent_bot: agent_bot)
        card = build(:bot_message_card)
        params = { content_type: 'cards', content_attributes: { items: [card] } }

        post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conversation.display_id),
             params: params,
             headers: { api_access_token: agent_bot.access_token.token },
             as: :json

        expect(response).to have_http_status(:success)
        expect(conversation.messages.count).to eq(1)
        expect(conversation.messages.first.content_type).to eq(params[:content_type])
      end
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/conversations/:id/messages' do
    let(:conversation) { create(:conversation, account: account) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user with access to conversation' do
      let(:agent) { create(:user, account: account, role: :agent) }

      before do
        create(:inbox_member, inbox: conversation.inbox, user: agent)
      end

      it 'shows the conversation' do
        get "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages",
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        expect(response).to conform_schema(200)
        expect(JSON.parse(response.body, symbolize_names: true)[:meta][:contact][:id]).to eq(conversation.contact_id)
      end

      it 'renders the sender of each message' do
        agent_bot = create(:agent_bot, account: account)
        contact_message = create(:message, account: account, conversation: conversation, sender: conversation.contact)
        agent_message = create(:message, account: account, conversation: conversation, message_type: :outgoing, sender: agent)
        bot_message = create(:message, account: account, conversation: conversation, message_type: :outgoing, sender: agent_bot)
        create(:message, :with_attachment, account: account, inbox: conversation.inbox, conversation: conversation)

        get "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages", headers: agent.create_new_auth_token, as: :json

        expect(response).to conform_schema(200)
        senders = response.parsed_body['payload'].to_h { |message| [message['id'], message['sender'].values_at('type', 'id')] }
        expect(senders).to include(contact_message.id => ['contact', conversation.contact_id], agent_message.id => ['user', agent.id],
                                   bot_message.id => ['agent_bot', agent_bot.id])
      end

      it 'renders the availability of an agent sender from the account user' do
        agent.account_users.find_by!(account: account).update!(availability: :busy, auto_offline: false)
        agent_message = create(:message, account: account, conversation: conversation, message_type: :outgoing, sender: agent)

        get "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages", headers: agent.create_new_auth_token, as: :json

        sender = response.parsed_body['payload'].find { |message| message['id'] == agent_message.id }['sender']
        expect(sender['availability_status']).to eq('busy')
      end

      it 'renders the conversation contact in the header when the contact sent a message on the page' do
        create(:message, account: account, conversation: conversation, sender: conversation.contact)

        get "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages", headers: agent.create_new_auth_token, as: :json

        expect(response.parsed_body['meta']['contact']).to eq(conversation.contact.reload.push_event_data.as_json)
      end

      it 'renders the conversation contact in the header when only an agent sent a message on the page' do
        create(:message, account: account, conversation: conversation, message_type: :outgoing, sender: agent)

        get "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages", headers: agent.create_new_auth_token, as: :json

        expect(response.parsed_body['meta']['contact']).to eq(conversation.contact.reload.push_event_data.as_json)
      end

      it 'runs the same number of statements for a page with 2 and with 5 attachments' do
        headers = agent.create_new_auth_token
        2.times { create(:message, :with_attachment, account: account, inbox: conversation.inbox, conversation: conversation) }
        for_two = statement_count(headers, 2)

        3.times { create(:message, :with_attachment, account: account, inbox: conversation.inbox, conversation: conversation) }
        for_five = statement_count(headers, 5)

        expect(for_five).to eq(for_two)
      end

      def statement_count(headers, attachment_count)
        statements = []
        callback = ->(_name, _start, _finish, _id, payload) { statements << payload[:sql] unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
        ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
          get "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages", headers: headers, as: :json
        end
        expect(response.parsed_body['payload'].sum { |message| message['attachments'].to_a.size }).to eq(attachment_count)
        statements.size
      end
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/conversations/:conversation_id/messages/:id' do
    let(:message) { create(:message, account: account, content_attributes: { bcc_emails: ['hello@chatwoot.com'] }) }
    let(:conversation) { message.conversation }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        delete "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages/#{message.id}"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user with access to conversation' do
      let(:agent) { create(:user, account: account, role: :agent) }

      before do
        create(:inbox_member, inbox: conversation.inbox, user: agent)
      end

      it 'deletes the message' do
        delete "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages/#{message.id}",
               headers: agent.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:success)
        expect(message.reload.content).to eq 'This message was deleted'
        expect(message.reload.deleted).to be true
        expect(message.reload.content_attributes['bcc_emails']).to be_nil
      end

      it 'keeps the forward marker on a deleted forwarded email' do
        message.update!(content_attributes: { forwarded_message_id: 1, to_emails: ['vendor@example.com'] })

        delete "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages/#{message.id}",
               headers: agent.create_new_auth_token,
               as: :json

        expect(message.reload.content_attributes).to eq('forwarded_message_id' => 1, 'deleted' => true)
      end

      it 'deletes interactive messages' do
        interactive_message = create(
          :message, message_type: :outgoing, content: 'test', content_type: 'input_select',
                    content_attributes: { 'items' => [{ 'title' => 'test', 'value' => 'test' }] },
                    conversation: conversation
        )

        delete "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages/#{interactive_message.id}",
               headers: agent.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:success)
        expect(interactive_message.reload.deleted).to be true
      end
    end

    context 'when the message id is invalid' do
      let(:agent) { create(:user, account: account, role: :agent) }

      before do
        create(:inbox_member, inbox: conversation.inbox, user: agent)
      end

      it 'returns not found error' do
        delete "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages/99999",
               headers: agent.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/conversations/:conversation_id/messages/:id/retry' do
    let(:message) do
      create(:message, account: account, status: :failed, content_attributes: { external_error: 'error', to_emails: ['vendor@example.com'] })
    end

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/conversations/#{message.conversation.display_id}/messages/#{message.id}/retry"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user with access to conversation' do
      let(:agent) { create(:user, account: account, role: :agent) }

      before do
        create(:inbox_member, inbox: message.conversation.inbox, user: agent)
      end

      it 'retries the message and keeps its delivery details' do
        post "/api/v1/accounts/#{account.id}/conversations/#{message.conversation.display_id}/messages/#{message.id}/retry",
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(message.reload.status).to eq('sent')
        expect(message.content_attributes['external_error']).to be_nil
        expect(message.content_attributes['to_emails']).to eq(['vendor@example.com'])
      end

      shared_context 'with a public Instagram comment reply' do
        let(:instagram_channel) { create(:channel_instagram, account: account) }
        let(:instagram_inbox) { instagram_channel.inbox }
        let(:comment_conversation) do
          create(:conversation, account: account, inbox: instagram_inbox,
                                additional_attributes: { type: 'instagram_comment', instagram_media_id: 'media-1' })
        end
        let(:target_comment) do
          create(:message, account: account, inbox: instagram_inbox, conversation: comment_conversation,
                           source_id: 'comment-original', created_at: 2.minutes.ago,
                           content_attributes: { type: 'instagram_comment', instagram_comment_id: 'comment-original',
                                                 instagram_media_id: 'media-1' })
        end
        let(:message) do
          create(:message, account: account, inbox: instagram_inbox, conversation: comment_conversation,
                           message_type: :outgoing, status: :failed, content: 'A public reply',
                           content_attributes: { in_reply_to: target_comment.id, external_error: 'Temporary failure' })
        end
      end

      context 'when retrying a public Instagram comment reply' do
        include_context 'with a public Instagram comment reply'

        it 'preserves the original target and delivers the retry to that comment after a newer comment arrives' do
          create(:message, account: account, inbox: instagram_inbox, conversation: comment_conversation,
                           source_id: 'comment-newer', created_at: message.created_at + 1.second,
                           content_attributes: { type: 'instagram_comment', instagram_comment_id: 'comment-newer',
                                                 instagram_media_id: 'media-1' })
          api_response = instance_double(HTTParty::Response, success?: true, parsed_response: { 'id' => 'retried-public-reply' })
          allow(HTTParty).to receive(:post).and_return(api_response)
          allow(SendReplyJob).to receive(:perform_later)

          post "/api/v1/accounts/#{account.id}/conversations/#{message.conversation.display_id}/messages/#{message.id}/retry",
               headers: agent.create_new_auth_token, as: :json

          expect(response).to have_http_status(:success)
          expect(message.reload.status).to eq('sent')
          expect(message.content_attributes).to include('instagram_comment_id' => 'comment-original',
                                                        'in_reply_to' => target_comment.id, 'in_reply_to_external_id' => 'comment-original')
          expect(message.external_error).to be_nil
          expect(SendReplyJob).to have_received(:perform_later).with(message.id)

          SendReplyJob.perform_now(message.id)

          expect(message.reload.source_id).to eq('retried-public-reply')
          expect(HTTParty).to have_received(:post).with(
            'https://graph.instagram.com/v22.0/comment-original/replies', hash_including(body: { message: message.outgoing_content })
          ).once
        end
      end

      context 'when the failed public reply is a template message' do
        include_context 'with a public Instagram comment reply'

        let(:message) do
          create(:message, account: account, inbox: instagram_inbox, conversation: comment_conversation,
                           message_type: :template, status: :failed, content: 'A public template reply', sender: agent,
                           content_attributes: { in_reply_to: target_comment.id, external_error: 'Temporary failure',
                                                 instagram_comment_id: 'comment-original',
                                                 in_reply_to_external_id: 'comment-original' })
        end

        it 'preserves the original target for retry' do
          create(:message, account: account, inbox: instagram_inbox, conversation: comment_conversation,
                           source_id: 'comment-newer', created_at: message.created_at + 1.second,
                           content_attributes: { type: 'instagram_comment', instagram_comment_id: 'comment-newer',
                                                 instagram_media_id: 'media-1' })
          api_response = instance_double(HTTParty::Response, success?: true, parsed_response: { 'id' => 'retried-template-reply' })
          allow(HTTParty).to receive(:post).and_return(api_response)
          allow(SendReplyJob).to receive(:perform_later)

          post "/api/v1/accounts/#{account.id}/conversations/#{message.conversation.display_id}/messages/#{message.id}/retry",
               headers: agent.create_new_auth_token, as: :json

          expect(response).to have_http_status(:success)
          expect(message.reload.content_attributes['instagram_comment_id']).to eq('comment-original')
          SendReplyJob.perform_now(message.id)

          expect(message.reload.source_id).to eq('retried-template-reply')
          expect(HTTParty).to have_received(:post).with(
            'https://graph.instagram.com/v22.0/comment-original/replies', hash_including(body: { message: message.outgoing_content })
          ).once
        end
      end
    end

    context 'when the message id is invalid' do
      let(:agent) { create(:user, account: account, role: :agent) }

      before do
        create(:inbox_member, inbox: message.conversation.inbox, user: agent)
      end

      it 'returns not found error' do
        post "/api/v1/accounts/#{account.id}/conversations/#{message.conversation.display_id}/messages/99999/retry",
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end

  describe 'PATCH /api/v1/accounts/{account.id}/conversations/:conversation_id/messages/:id' do
    let(:api_channel) { create(:channel_api, account: account) }
    let(:api_inbox) { create(:inbox, channel: api_channel, account: account) }
    let(:agent) { create(:user, account: account, role: :agent) }
    let!(:conversation) { create(:conversation, inbox: api_inbox, account: account) }
    let!(:message) { create(:message, conversation: conversation, account: account, status: :sent) }

    context 'when unauthenticated' do
      it 'returns unauthorized' do
        patch api_v1_account_conversation_message_url(account_id: account.id, conversation_id: conversation.display_id, id: message.id)
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when authenticated agent' do
      context 'when agent has non-API inbox' do
        let(:inbox) { create(:inbox, account: account) }
        let(:agent) { create(:user, account: account, role: :agent) }
        let!(:conversation) { create(:conversation, inbox: inbox, account: account) }

        before { create(:inbox_member, inbox: inbox, user: agent) }

        it 'returns forbidden' do
          patch api_v1_account_conversation_message_url(
            account_id: account.id,
            conversation_id: conversation.display_id,
            id: message.id
          ), params: { status: 'failed', external_error: 'err' }, headers: agent.create_new_auth_token, as: :json
          expect(response).to have_http_status(:forbidden)
        end
      end

      context 'when agent has API inbox' do
        before { create(:inbox_member, inbox: api_inbox, user: agent) }

        it 'uses StatusUpdateService to perform status update' do
          service = instance_double(Messages::StatusUpdateService)
          expect(Messages::StatusUpdateService).to receive(:new)
            .with(message, 'failed', 'err123')
            .and_return(service)
          expect(service).to receive(:perform)
          patch api_v1_account_conversation_message_url(
            account_id: account.id,
            conversation_id: conversation.display_id,
            id: message.id
          ), params: { status: 'failed', external_error: 'err123' }, headers: agent.create_new_auth_token, as: :json
        end

        it 'updates status to failed with external_error' do
          patch api_v1_account_conversation_message_url(
            account_id: account.id,
            conversation_id: conversation.display_id,
            id: message.id
          ), params: { status: 'failed', external_error: 'err123' }, headers: agent.create_new_auth_token, as: :json

          expect(response).to have_http_status(:success)
          expect(message.reload.status).to eq('failed')
          expect(message.reload.external_error).to eq('err123')
        end
      end
    end
  end
end
