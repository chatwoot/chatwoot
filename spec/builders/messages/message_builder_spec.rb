require 'rails_helper'

describe Messages::MessageBuilder do
  subject(:message_builder) { described_class.new(user, conversation, params).perform }

  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:inbox_member) { create(:inbox_member, inbox: inbox, account: account) }
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:message_for_reply) { create(:message, conversation: conversation) }
  let(:params) do
    ActionController::Parameters.new({
                                       content: 'test'
                                     })
  end

  describe '#perform' do
    it 'creates a message' do
      message = message_builder
      expect(message.content).to eq params[:content]
    end
  end

  describe '#content_attributes' do
    context 'when content_attributes is a JSON string' do
      let(:params) do
        ActionController::Parameters.new({
                                           content: 'test',
                                           content_attributes: "{\"in_reply_to\":#{message_for_reply.id}}"
                                         })
      end

      it 'parses content_attributes from JSON string' do
        message = described_class.new(user, conversation, params).perform
        expect(message.content_attributes).to include(in_reply_to: message_for_reply.id)
      end
    end

    context 'when content_attributes is a hash' do
      let(:params) do
        ActionController::Parameters.new({
                                           content: 'test',
                                           content_attributes: { in_reply_to: message_for_reply.id }
                                         })
      end

      it 'uses content_attributes as provided' do
        message = described_class.new(user, conversation, params).perform
        expect(message.content_attributes).to include(in_reply_to: message_for_reply.id)
      end
    end

    context 'when content_attributes is absent' do
      let(:params) do
        ActionController::Parameters.new({ content: 'test' })
      end

      it 'defaults to an empty hash' do
        message = message_builder
        expect(message.content_attributes).to eq({})
      end
    end

    context 'when content_attributes is nil' do
      let(:params) do
        ActionController::Parameters.new({
                                           content: 'test',
                                           content_attributes: nil
                                         })
      end

      it 'defaults to an empty hash' do
        message = message_builder
        expect(message.content_attributes).to eq({})
      end
    end

    context 'when content_attributes is an invalid JSON string' do
      let(:params) do
        ActionController::Parameters.new({
                                           content: 'test',
                                           content_attributes: 'invalid_json'
                                         })
      end

      it 'defaults to an empty hash' do
        message = message_builder
        expect(message.content_attributes).to eq({})
      end
    end
  end

  describe '#perform when message_type is not a message type name' do
    let(:channel_api) { create(:channel_api, account: account) }
    let(:conversation) { create(:conversation, inbox: channel_api.inbox, account: account) }

    [0, 1, 2, 3, '0', 'unknown'].each do |message_type|
      context "when message_type is #{message_type.inspect}" do
        let(:params) { ActionController::Parameters.new({ content: 'test', message_type: message_type }) }

        it 'raises without creating a message' do
          expect { message_builder }.to raise_error("Invalid message_type \"#{message_type}\". Use one of: outgoing, incoming.")
          expect(conversation.messages.count).to eq(0)
        end
      end
    end
  end

  describe '#perform when message_type is incoming' do
    context 'when channel is not api' do
      let(:params) do
        ActionController::Parameters.new({
                                           content: 'test',
                                           message_type: 'incoming'
                                         })
      end

      it 'creates throws error when channel is not api' do
        expect { message_builder }.to raise_error 'message_type "incoming" is only allowed in API inboxes.'
      end
    end

    context 'when channel is api' do
      let(:channel_api) { create(:channel_api, account: account) }
      let(:conversation) { create(:conversation, inbox: channel_api.inbox, account: account) }
      let(:params) do
        ActionController::Parameters.new({
                                           content: 'test',
                                           message_type: 'incoming'
                                         })
      end

      it 'creates message when channel is api' do
        message = message_builder
        expect(message.message_type).to eq params[:message_type]
      end
    end

    context 'when attachment messages' do
      let(:params) do
        ActionController::Parameters.new({
                                           content: 'test',
                                           attachments: [Rack::Test::UploadedFile.new('spec/assets/avatar.png', 'image/png')]
                                         })
      end

      it 'creates message with attachments' do
        message = message_builder
        expect(message.attachments.first.file_type).to eq 'image'
      end

      context 'when DIRECT_UPLOAD_ENABLED' do
        let(:params) do
          ActionController::Parameters.new({
                                             content: 'test',
                                             attachments: [get_blob_for('spec/assets/avatar.png', 'image/png').signed_id]
                                           })
        end

        it 'creates message with attachments' do
          message = message_builder
          expect(message.attachments.first.file_type).to eq 'image'
        end
      end
    end

    context 'when is_voice_message is true' do
      let(:params) do
        ActionController::Parameters.new({
                                           content: 'test',
                                           attachments: [Rack::Test::UploadedFile.new('spec/assets/sample.ogg', 'audio/ogg')],
                                           is_voice_message: true
                                         })
      end

      it 'sets is_voice_message in attachment meta' do
        message = message_builder
        expect(message.attachments.first.meta).to include('is_voice_message' => true)
      end
    end

    context 'when is_voice_message is not provided' do
      let(:params) do
        ActionController::Parameters.new({
                                           content: 'test',
                                           attachments: [Rack::Test::UploadedFile.new('spec/assets/avatar.png', 'image/png')]
                                         })
      end

      it 'does not set is_voice_message in attachment meta' do
        message = message_builder
        expect(message.attachments.first.meta).not_to include('is_voice_message')
      end
    end

    context 'when forwarding a message in a non email inbox' do
      let(:params) do
        ActionController::Parameters.new({ content: 'test', to_emails: 'vendor@example.com',
                                           content_attributes: { forwarded_message_id: message_for_reply.id }.to_json })
      end

      it 'rejects the message' do
        expect { message_builder }.to raise_error 'Forwarded emails need an email inbox'
      end
    end

    context 'when email channel messages' do
      let!(:channel_email) { create(:channel_email, account: account) }
      let(:inbox_member) { create(:inbox_member, inbox: channel_email.inbox) }
      let(:conversation) { create(:conversation, inbox: channel_email.inbox, account: account) }
      let(:params) do
        ActionController::Parameters.new({ cc_emails: 'test_cc_mail@test.com', bcc_emails: 'test_bcc_mail@test.com' })
      end

      it 'creates message with content_attributes for cc and bcc email addresses' do
        message = message_builder

        expect(message.content_attributes[:cc_emails]).to eq [params[:cc_emails]]
        expect(message.content_attributes[:bcc_emails]).to eq [params[:bcc_emails]]
      end

      it 'does not create message with wrong cc and bcc email addresses' do
        params = ActionController::Parameters.new({ cc_emails: 'test.com', bcc_emails: 'test_bcc.com' })
        expect { described_class.new(user, conversation, params).perform }.to raise_error 'Invalid email address'
      end

      it 'strips off whitespace before saving cc_emails and bcc_emails' do
        cc_emails = ' test1@test.com , test2@test.com, test3@test.com'
        bcc_emails = 'test1@test.com,test2@test.com, test3@test.com '
        params = ActionController::Parameters.new({ cc_emails: cc_emails, bcc_emails: bcc_emails })

        message = described_class.new(user, conversation, params).perform

        expect(message.content_attributes[:cc_emails]).to eq ['test1@test.com', 'test2@test.com', 'test3@test.com']
        expect(message.content_attributes[:bcc_emails]).to eq ['test1@test.com', 'test2@test.com', 'test3@test.com']
      end

      it 'saves the subject on the message' do
        params = ActionController::Parameters.new({ content: 'test', subject: 'Refund approved' })

        message = described_class.new(user, conversation, params).perform

        expect(message.content_attributes.dig(:email, :subject)).to eq 'Refund approved'
        expect(message.content_attributes.dig(:email, :html_content, :full)).to be_present
      end

      it 'does not save a blank subject' do
        params = ActionController::Parameters.new({ content: 'test', subject: ' ' })

        message = described_class.new(user, conversation, params).perform

        expect(message.content_attributes[:email]).not_to have_key(:subject)
      end

      context 'when the account has a channel email limit' do
        before do
          allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
          allow(conversation.account).to receive(:channel_email_rate_limited?).and_return(true)
          InstallationConfig.where(name: 'ACCOUNT_CHANNEL_EMAILS_LIMIT').first_or_create(value: 3)
        end

        it 'raises when the daily limit is reached' do
          conversation.account.reserve_channel_email_send_capacity(2)

          expect { message_builder }.to raise_error(CustomExceptions::Account::EmailLimitExceeded)
        end

        it 'raises when a message has too many recipients' do
          params = ActionController::Parameters.new({ content: 'test', bcc_emails: (1..11).map { |i| "user#{i}@example.com" }.join(',') })

          expect { described_class.new(user, conversation, params).perform }
            .to raise_error(ActiveRecord::RecordInvalid, /#{I18n.t('errors.messages.email_recipients_limit_exceeded', count: 10)}/)
        end

        it 'still saves a private note at the limit' do
          conversation.account.reserve_channel_email_send_capacity(3)
          params = ActionController::Parameters.new({ content: 'test', cc_emails: 'a@example.com', private: true })

          expect(described_class.new(user, conversation, params).perform).to be_persisted
        end

        it 'still saves a message that came from the channel at the limit' do
          conversation.account.reserve_channel_email_send_capacity(3)
          params = ActionController::Parameters.new({ content: 'test', source_id: 'external-id' })

          expect(described_class.new(user, conversation, params).perform).to be_persisted
        end
      end

      it 'does not save the subject on a private note' do
        params = ActionController::Parameters.new({ content: 'test', subject: 'Refund approved', private: true })

        message = described_class.new(user, conversation, params).perform

        expect(message.content_attributes[:email]).to be_nil
      end

      context 'when forwarding a message' do
        let(:forwarded_message) { create(:message, conversation: conversation, account: account, message_type: :incoming) }
        let(:forwarded_attachment) do
          attachment = forwarded_message.attachments.new(account_id: account.id, file_type: :image)
          attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
          attachment.save!
          attachment
        end
        let(:params) do
          ActionController::Parameters.new({
                                             content: 'Forwarding this',
                                             private: 'false',
                                             to_emails: 'vendor@example.com',
                                             email_html_content: '<p>Forwarding this</p><p>Edited body</p>',
                                             content_attributes: { forwarded_message_id: forwarded_message.id }.to_json,
                                             forwarded_attachment_ids: [forwarded_attachment.id]
                                           })
        end

        it 'copies the selected attachments of the forwarded message' do
          message = message_builder

          expect(message.content_attributes[:forwarded_message_id]).to eq forwarded_message.id
          expect(message.content_attributes[:to_emails]).to eq ['vendor@example.com']
          expect(message.attachments.map { |attachment| attachment.file.blob }).to eq [forwarded_attachment.file.blob]
        end

        it 'keeps the edited html when the private flag arrives as a multipart string' do
          message = message_builder

          expect(message.private).to be(false)
          expect(message.content_attributes.dig(:email, :html_content, :reply)).to eq('<p>Forwarding this</p><p>Edited body</p>')
        end

        it 'rejects a private forward' do
          params[:private] = true

          expect { message_builder }.to raise_error 'Forwarded emails cannot be private'
        end

        it 'ignores attachments that do not belong to the forwarded message' do
          other_message = create(:message, conversation: conversation, account: account)
          other_attachment = other_message.attachments.new(account_id: account.id, file_type: :image)
          other_attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
          other_attachment.save!
          params[:forwarded_attachment_ids] = [other_attachment.id]

          expect(message_builder.attachments).to be_empty
        end

        it 'raises when the forwarded message belongs to another conversation' do
          params[:content_attributes] = { forwarded_message_id: create(:message, account: account).id }.to_json

          expect { message_builder }.to raise_error(ActiveRecord::RecordNotFound)
        end

        it 'raises when no recipient is given' do
          params[:to_emails] = ''

          expect { message_builder }.to raise_error(StandardError, 'Forwarded emails need a recipient')
        end
      end

      it 'accepts semicolon separated cc_emails and bcc_emails' do
        params = ActionController::Parameters.new({ cc_emails: 'test1@test.com;test2@test.com',
                                                    bcc_emails: 'test3@test.com; test4@test.com' })

        message = described_class.new(user, conversation, params).perform

        expect(message.content_attributes[:cc_emails]).to eq ['test1@test.com', 'test2@test.com']
        expect(message.content_attributes[:bcc_emails]).to eq ['test3@test.com', 'test4@test.com']
      end

      it 'accepts space separated cc_emails and bcc_emails' do
        params = ActionController::Parameters.new({ cc_emails: 'test1@test.com test2@test.com',
                                                    bcc_emails: 'test3@test.com  test4@test.com' })

        message = described_class.new(user, conversation, params).perform

        expect(message.content_attributes[:cc_emails]).to eq ['test1@test.com', 'test2@test.com']
        expect(message.content_attributes[:bcc_emails]).to eq ['test3@test.com', 'test4@test.com']
      end

      it 'extracts the address from display name forms without splitting on the name' do
        cc_emails = 'Jane Smith <jane@test.com>, John Doe <john@test.com>'
        params = ActionController::Parameters.new({ cc_emails: cc_emails })

        message = described_class.new(user, conversation, params).perform

        expect(message.content_attributes[:cc_emails]).to eq ['jane@test.com', 'john@test.com']
      end

      it 'keeps a comma inside a quoted display name intact' do
        params = ActionController::Parameters.new({ cc_emails: '"Doe, John" <john@test.com>, jane@test.com' })

        message = described_class.new(user, conversation, params).perform

        expect(message.content_attributes[:cc_emails]).to eq ['john@test.com', 'jane@test.com']
      end

      it 'keeps a quoted display name that contains an escaped quote' do
        # `display_name` comes back unquoted and unescaped, so it cannot be matched back against
        # the raw input; the address's own `raw` source is what says it was quoted.
        params = ActionController::Parameters.new({ cc_emails: '"support@test.com \\"team\\"" <agent@test.com>, jane@test.com' })

        message = described_class.new(user, conversation, params).perform

        expect(message.content_attributes[:cc_emails]).to eq ['agent@test.com', 'jane@test.com']
      end

      it 'rejects an unparseable recipient instead of dropping it' do
        params = ActionController::Parameters.new({ cc_emails: 'Jane <' })

        expect { described_class.new(user, conversation, params).perform }.to raise_error 'Invalid email address'
      end

      it 'keeps an email-like quoted display name' do
        params = ActionController::Parameters.new({ cc_emails: '"support@test.com" <agent@test.com>' })
        message = described_class.new(user, conversation, params).perform

        expect(message.content_attributes[:cc_emails]).to eq ['agent@test.com']
      end

      it 'accepts semicolon separated display name forms' do
        cc_emails = 'Jane Smith <jane@test.com>; John Doe <john@test.com>'
        params = ActionController::Parameters.new({ cc_emails: cc_emails })

        message = described_class.new(user, conversation, params).perform

        expect(message.content_attributes[:cc_emails]).to eq ['jane@test.com', 'john@test.com']
      end

      it 'rejects a bare address followed by a display name instead of dropping the first one' do
        params = ActionController::Parameters.new({ cc_emails: 'jane@test.com John Doe <john@test.com>' })

        expect { described_class.new(user, conversation, params).perform }.to raise_error 'Invalid email address'
      end

      context 'when custom email content is provided' do
        it 'creates message with custom HTML email content' do
          params = ActionController::Parameters.new({
                                                      content: 'Regular message content',
                                                      email_html_content: '<p>Custom <strong>HTML</strong> content</p>'
                                                    })

          message = described_class.new(user, conversation, params).perform

          expect(message.content_attributes.dig('email', 'html_content', 'full')).to eq '<p>Custom <strong>HTML</strong> content</p>'
          expect(message.content_attributes.dig('email', 'html_content', 'reply')).to eq '<p>Custom <strong>HTML</strong> content</p>'
          expect(message.content_attributes.dig('email', 'text_content', 'full')).to eq 'Regular message content'
          expect(message.content_attributes.dig('email', 'text_content', 'reply')).to eq 'Regular message content'
        end

        it 'does not process custom email content for private messages' do
          params = ActionController::Parameters.new({
                                                      content: 'Regular message content',
                                                      email_html_content: '<p>Custom HTML content</p>',
                                                      private: true
                                                    })

          message = described_class.new(user, conversation, params).perform

          expect(message.content_attributes.dig('email', 'html_content')).to be_nil
          expect(message.content_attributes.dig('email', 'text_content')).to be_nil
        end

        it 'falls back to default behavior when no custom email content is provided' do
          params = ActionController::Parameters.new({
                                                      content: 'Regular **markdown** content'
                                                    })

          message = described_class.new(user, conversation, params).perform

          expect(message.content_attributes.dig('email', 'html_content', 'full')).to include('<strong>markdown</strong>')
          expect(message.content_attributes.dig('email', 'text_content', 'full')).to eq 'Regular **markdown** content'
        end
      end

      context 'when liquid templates are present in email content' do
        let(:contact) { create(:contact, name: 'John', email: 'john@example.com') }
        let(:conversation) { create(:conversation, inbox: channel_email.inbox, account: account, contact: contact) }

        it 'processes liquid variables in email content' do
          params = ActionController::Parameters.new({
                                                      content: 'Hello {{contact.name}}, your email is {{contact.email}}'
                                                    })

          message = described_class.new(user, conversation, params).perform

          expect(message.content_attributes.dig('email', 'html_content', 'full')).to include('Hello John')
          expect(message.content_attributes.dig('email', 'html_content', 'full')).to include('john@example.com')
          expect(message.content_attributes.dig('email', 'text_content', 'full')).to eq 'Hello John, your email is john@example.com'
        end

        it 'does not process liquid in code blocks' do
          params = ActionController::Parameters.new({
                                                      content: 'Hello {{contact.name}}, use this code: `{{contact.email}}`'
                                                    })

          message = described_class.new(user, conversation, params).perform

          expect(message.content_attributes.dig('email', 'text_content', 'full')).to eq 'Hello John, use this code: `{{contact.email}}`'
        end

        it 'handles broken liquid syntax gracefully' do
          params = ActionController::Parameters.new({
                                                      content: 'Hello {{contact.name}  {{invalid}}'
                                                    })

          message = described_class.new(user, conversation, params).perform

          expect(message.content_attributes.dig('email', 'text_content', 'full')).to eq 'Hello {{contact.name}  {{invalid}}'
        end

        it 'does not process liquid for incoming messages' do
          params = ActionController::Parameters.new({
                                                      content: 'Hello {{contact.name}}',
                                                      message_type: 'incoming'
                                                    })

          api_channel = create(:channel_api, account: account)
          api_conversation = create(:conversation, inbox: api_channel.inbox, account: account, contact: contact)

          message = described_class.new(user, api_conversation, params).perform

          expect(message.content).to eq 'Hello {{contact.name}}'
        end

        it 'does not process liquid for private messages' do
          params = ActionController::Parameters.new({
                                                      content: 'Hello {{contact.name}}',
                                                      private: true
                                                    })

          message = described_class.new(user, conversation, params).perform

          expect(message.content_attributes.dig('email', 'html_content')).to be_nil
          expect(message.content_attributes.dig('email', 'text_content')).to be_nil
        end
      end
    end
  end
end
