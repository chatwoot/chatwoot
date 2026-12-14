# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ConversationReplyMailer do
  describe 'reply' do
    let!(:account) { create(:account) }
    let!(:agent) { create(:user, email: 'agent1@example.com', account: account) }
    let(:class_instance) { described_class.new }
    let(:email_channel) { create(:channel_email, account: account) }

    before do
      allow(described_class).to receive(:new).and_return(class_instance)
      allow(class_instance).to receive(:smtp_config_set_or_development?).and_return(true)
    end

    context 'with summary' do
      let(:conversation) { create(:conversation, account: account, assignee: agent) }
      let(:message) do
        create(:message,
               account: account,
               conversation: conversation,
               content_attributes: {
                 cc_emails: 'agent_cc1@example.com',
                 bcc_emails: 'agent_bcc1@example.com'
               })
      end
      let(:new_message) do
        create(:message,
               account: account,
               conversation: conversation,
               content_attributes: {
                 cc_emails: 'agent_cc2@example.com',
                 bcc_emails: 'agent_bcc2@example.com'
               })
      end
      let(:cc_message) do
        create(:message,
               account: account,
               message_type: :outgoing,
               conversation: conversation,
               content_attributes: {
                 cc_emails: 'agent_cc1@example.com',
                 bcc_emails: 'agent_bcc1@example.com'
               })
      end

      let(:private_message) { create(:message, account: account, content: 'This is a private message', conversation: conversation) }
      let(:mail) { described_class.reply_with_summary(message.conversation, message.id).deliver_now }
      let(:cc_mail) { described_class.reply_with_summary(cc_message.conversation, message.id).deliver_now }

      it 'renders the default subject' do
        expect(mail.subject).to eq("[##{message.conversation.display_id}] New messages on this conversation")
      end

      it 'renders the subject in conversation as reply' do
        conversation.additional_attributes = { 'mail_subject': 'Mail Subject' }
        conversation.save!
        new_message.save!
        expect(mail.subject).to eq('Re: Mail Subject')
      end

      it 'not have private notes' do
        # make the message private
        private_message.private = true
        private_message.save!

        expect(mail.body.decoded).not_to include(private_message.content)
        expect(mail.body.decoded).to include(message.content)
      end

      it 'will not send email if conversation is already viewed by contact' do
        create(:message, message_type: 'outgoing', account: account, conversation: conversation)
        conversation.update(contact_last_seen_at: Time.zone.now)
        expect(mail).to be_nil
      end

      it 'will send email to cc and bcc email addresses' do
        expect(cc_mail.cc.first).to eq(cc_message.content_attributes[:cc_emails])
        expect(cc_mail.bcc.first).to eq(cc_message.content_attributes[:bcc_emails])
      end

      it 'renders the Coliving logo, greeting and sender labels without the brand footer' do
        create(:message, message_type: 'outgoing', account: account, conversation: conversation, sender: agent)

        body = mail.body.decoded
        expect(body).to include('src="https://coliving.com/images/logo-big-black.png"')
        expect(body).to include("Hi #{conversation.contact.name},")
        expect(body).to include('You have new messages on your conversation.')
        expect(body).to include('<b>You</b>')
        expect(body).to include("<b>#{agent.available_name}</b>")
        expect(body).not_to include('This email was sent by')
      end

      it 'renders the four latest eligible messages in chronological order followed by reply instructions' do
        queued_message = message
        timestamp = queued_message.created_at
        6.times do |index|
          message_type = index.even? ? :incoming : :outgoing
          create(:message, message_type: message_type, account: account, conversation: conversation,
                           content: "Visible message #{index + 1}", created_at: timestamp)
        end
        create(:message, account: account, conversation: conversation, private: true, content: 'Internal note')
        create(:message, account: account, conversation: conversation, message_type: :template, content: 'Hidden template')

        body = mail.body.decoded
        expect(body.scan(/Visible message \d+/)).to eq(['Visible message 3', 'Visible message 4', 'Visible message 5', 'Visible message 6'])
        expect(body).to match(/Visible message 6.*To continue the conversation, just reply to this email\./m)
        expect(body).not_to include(queued_message.content)
        expect(body).not_to include('Internal note')
        expect(body).not_to include('Hidden template')
      end

      it 'renders the csat survey prompt as a link' do
        create(:message, message_type: 'template', content_type: 'input_csat', account: account, conversation: conversation, sender: agent)

        body = mail.body.decoded
        expect(body).to include(%(Click <a target="_blank" href="#{conversation.csat_survey_link}">here</a> to rate the conversation.))
      end

      context 'with message timestamps' do
        around do |example|
          travel_to(Time.utc(2026, 7, 15, 0, 30)) { example.run }
        end

        before do
          message.update!(created_at: Time.utc(2026, 7, 14, 22, 23))
          create(:message, message_type: :outgoing, account: account, conversation: conversation,
                           sender: agent, created_at: Time.utc(2026, 7, 14, 23, 34))
        end

        it 'uses the inbox timezone and 24-hour time when the recipient location is unknown' do
          conversation.inbox.update!(timezone: 'Europe/Oslo')
          create(:message, account: account, conversation: conversation, created_at: Time.utc(2026, 7, 13, 20, 23))
          create(:message, account: account, conversation: conversation, created_at: Time.utc(2026, 7, 14, 21, 34))

          timestamps = Nokogiri::HTML(mail.body.decoded).css('time')
          expect(timestamps.map(&:text)).to eq(['13 Jul · 22:23', '14 Jul · 23:34', '00:23', '01:34'])
        end

        it 'uses 12-hour time and the recipient timezone for a US contact' do
          conversation.contact.update!(additional_attributes: { 'country_code' => 'us' }, custom_attributes: { 'timezone' => 'America/Los_Angeles' })

          timestamps = Nokogiri::HTML(mail.body.decoded).css('time')
          expect(timestamps.map(&:text)).to eq(['3:23 PM', '4:34 PM'])
        end

        it 'uses 12-hour time and dates from the UK timezone without an explicit timezone' do
          conversation.contact.update!(additional_attributes: { 'country' => 'United Kingdom' })

          timestamps = Nokogiri::HTML(mail.body.decoded).css('time')
          expect(timestamps.map(&:text)).to eq(['14 Jul · 11:23 PM', '12:34 AM'])
        end
      end
    end

    context 'without assignee' do
      let(:conversation) { create(:conversation, assignee: nil) }
      let(:message) { create(:message, message_type: :outgoing, conversation: conversation) }
      let(:mail) { described_class.reply_with_summary(message.conversation, message.id).deliver_now }

      it 'has correct name' do
        expect(mail[:from].display_names).to eq(["#{message.sender.available_name} from #{message.conversation.inbox.sanitized_name}"])
      end
    end

    context 'without summary' do
      let(:conversation) { create(:conversation, assignee: agent, account: account).reload }
      let(:message_1) { create(:message, conversation: conversation, account: account, content: 'Outgoing Message 1').reload }
      let(:message_2) { build(:message, conversation: conversation, account: account, message_type: 'outgoing', content: 'Outgoing Message 2') }
      let(:private_message) do
        create(:message,
               content: 'This is a private message',
               conversation: conversation,
               account: account,
               message_type: 'outgoing').reload
      end
      let(:mail) { described_class.reply_without_summary(message_2.conversation, message_2.id).deliver_now }

      before do
        message_2.save!
      end

      it 'renders the default subject' do
        expect(mail.subject).to eq("[##{message_2.conversation.display_id}] New messages on this conversation")
      end

      it 'renders the subject in conversation' do
        conversation.additional_attributes = { 'mail_subject': 'Mail Subject' }
        conversation.save!
        expect(mail.subject).to eq('Mail Subject')
      end

      it 'not have private notes' do
        # make the message private
        private_message.private = true
        private_message.save!
        expect(mail.body.decoded).not_to include(private_message.content)
      end

      it 'onlies have the messages sent by the agent' do
        expect(mail.body.decoded).not_to include(message_1.content)
        expect(mail.body.decoded).to include(message_2.content)
      end

      it 'will not send email if conversation is already viewed by contact' do
        create(:message, message_type: 'outgoing', account: account, conversation: conversation)
        conversation.update(contact_last_seen_at: Time.zone.now)
        expect(mail).to be_nil
      end
    end

    context 'without summary for a non-email inbox' do
      let(:inbox) { create(:inbox, account: account, channel: create(:channel_widget, account: account)) }
      let(:conversation) { create(:conversation, assignee: agent, account: account, inbox: inbox) }
      let!(:incoming_email_message) do
        create(:message, conversation: conversation, account: account, message_type: :incoming, content_type: :incoming_email)
      end
      let!(:outgoing_message) do
        create(:message, conversation: conversation, account: account, message_type: :outgoing, content: 'Outgoing email reply')
      end
      let(:mail) { described_class.reply_without_summary(conversation, incoming_email_message.id).deliver_now }

      it 'applies the account branded email layout' do
        account.enable_features!(:branded_email_templates)
        create(:email_template, :layout, account: account, body: '<html><body>Account Brand {{ content_for_layout }}</body></html>')

        expect(mail.decoded).to include('Account Brand')
        expect(mail.decoded).to include(outgoing_message.content)
      end

      it 'uses the Coliving layout instead of the installation layout without an account override' do
        account.enable_features!(:branded_email_templates)
        create(:email_template, :layout, body: '<html><body>Installation Brand {{ content_for_layout }}</body></html>')

        expect(mail.decoded).not_to include('Installation Brand')
        expect(mail.decoded).to include('src="https://coliving.com/images/logo-big-black.png"')
        expect(mail.decoded).to include(outgoing_message.content)
      end
    end

    context 'with references header' do
      let(:conversation) { create(:conversation, assignee: agent, inbox: email_channel.inbox, account: account).reload }
      let(:message) { create(:message, conversation: conversation, account: account, message_type: 'outgoing', content: 'Outgoing Message 2') }
      let(:mail) { described_class.email_reply(message).deliver_now }

      context 'when starting a new conversation' do
        let(:first_outgoing_message) do
          create(:message,
                 conversation: conversation,
                 account: account,
                 message_type: 'outgoing',
                 content: 'First outgoing message')
        end
        let(:mail) { described_class.email_reply(first_outgoing_message).deliver_now }

        it 'has only the conversation reference' do
          # When starting a conversation, references will have the default conversation ID
          # Extract domain from the actual references header to handle dynamic domain selection
          actual_domain = mail.references.split('@').last
          expected_reference = "account/#{account.id}/conversation/#{conversation.uuid}@#{actual_domain}"
          expect(mail.references).to eq(expected_reference)
        end
      end

      context 'when replying to a message with no references' do
        let(:incoming_message) do
          create(:message,
                 conversation: conversation,
                 account: account,
                 message_type: 'incoming',
                 source_id: '<incoming-123@example.com>',
                 content: 'Incoming message',
                 content_attributes: {
                   'email' => {
                     'message_id' => 'incoming-123@example.com'
                   }
                 })
        end
        let(:reply_message) do
          create(:message,
                 conversation: conversation,
                 account: account,
                 message_type: 'outgoing',
                 content: 'Reply to incoming')
        end
        let(:mail) { described_class.email_reply(reply_message).deliver_now }

        before do
          incoming_message
        end

        it 'includes only the in_reply_to id in references' do
          # References should only have the incoming message ID when no prior references exist
          expect(mail.references).to eq('incoming-123@example.com')
        end
      end

      context 'when replying to a message that has references' do
        let(:incoming_message_with_refs) do
          create(:message,
                 conversation: conversation,
                 account: account,
                 message_type: 'incoming',
                 source_id: '<incoming-456@example.com>',
                 content: 'Incoming with references',
                 content_attributes: {
                   'email' => {
                     'message_id' => 'incoming-456@example.com',
                     'references' => ['<ref-1@example.com>', '<ref-2@example.com>']
                   }
                 })
        end
        let(:reply_message) do
          create(:message,
                 conversation: conversation,
                 account: account,
                 message_type: 'outgoing',
                 content: 'Reply to message with refs')
        end
        let(:mail) { described_class.email_reply(reply_message).deliver_now }

        before do
          incoming_message_with_refs
        end

        it 'includes existing references plus the in_reply_to id' do
          # Rails returns references as an array when multiple values are present
          expected_references = ['ref-1@example.com', 'ref-2@example.com', 'incoming-456@example.com']
          expect(mail.references).to eq(expected_references)
        end
      end
    end

    context 'with email reply' do
      let(:conversation) { create(:conversation, assignee: agent, inbox: email_channel.inbox, account: account).reload }
      let(:message) { create(:message, conversation: conversation, account: account, message_type: 'outgoing', content: 'Outgoing Message 2') }
      let(:mail) { described_class.email_reply(message).deliver_now }

      it 'renders the subject' do
        expect(mail.subject).to eq("[##{message.conversation.display_id}] New messages on this conversation")
      end

      it 'renders the direct email body and reply instructions in the Coliving layout' do
        body = mail.body.decoded
        expect(body).to include('src="https://coliving.com/images/logo-big-black.png"')
        expect(body).to include(message.content, 'To continue the conversation, just reply to this email.')
        expect(body).not_to include('This email was sent by')
      end

      it 'does not apply branded email layout when feature is disabled' do
        create(
          :email_template,
          :layout,
          account: account,
          inbox: conversation.inbox,
          body: '<html><body>Inbox Brand {{ content_for_layout }}</body></html>'
        )

        expect(mail.decoded).not_to include('Inbox Brand')
        expect(mail.decoded).to include(message.content)
      end

      it 'exposes the reply sender in inbox branded email layouts' do
        account.enable_features!(:branded_email_templates)
        conversation.inbox.update!(business_name: 'Acme Support')
        create(
          :email_template,
          :layout,
          account: account,
          inbox: conversation.inbox,
          body: [
            '<html><body><header>{{ inbox.business_name }}</header>',
            '{{ content_for_layout }}',
            '<span>{{ agent.email }}</span>',
            '<footer>{{ message.sender_display_name }}</footer></body></html>'
          ].join
        )

        expect(mail.decoded).to include('Acme Support')
        expect(mail.decoded).to include(message.content)
        expect(message.sender).not_to eq(agent)
        expect(mail.decoded).to include(message.sender.email)
        expect(mail.decoded).to include(message.sender.available_name)
      end

      it 'falls back to account branded email layout when inbox layout is absent' do
        account.enable_features!(:branded_email_templates)
        create(
          :email_template,
          :layout,
          account: account,
          body: '<html><body>Account Brand {{ content_for_layout }}</body></html>'
        )

        expect(mail.decoded).to include('Account Brand')
        expect(mail.decoded).to include(message.content)
      end

      it 'applies inbox branded email layout to template messages' do
        account.enable_features!(:branded_email_templates)
        create(
          :email_template,
          :layout,
          account: account,
          inbox: conversation.inbox,
          body: '<html><body>Template Brand {{ content_for_layout }}</body></html>'
        )
        template_message = create(:message, conversation: conversation, account: account, message_type: :template, content_type: :text,
                                            content: 'Automation template response', sender: agent)

        template_mail = described_class.email_reply(template_message).deliver_now

        expect(template_mail.decoded).to include('Template Brand')
        expect(template_mail.decoded).to include('Automation template response')
      end

      it 'builds messageID properly' do
        expect(mail.message_id).to eq("conversation/#{conversation.uuid}/messages/#{message.id}@#{conversation.account.domain}")
      end

      context 'when a newer outgoing message exists in the conversation' do
        let!(:message) do
          create(:message, conversation: conversation, account: account, message_type: 'outgoing', content: 'Looping in the vendor',
                           content_attributes: { to_emails: ['customer@example.com'], cc_emails: ['vendor@example.com'],
                                                 bcc_emails: ['audit@example.com'] })
        end

        it 'sends to the recipients of the message being delivered' do
          # a private note added right after the reply carries empty recipient lists
          create(:message, conversation: conversation, account: account, message_type: 'outgoing', private: true,
                           content: 'Vendor has been looped in',
                           content_attributes: { to_emails: [], cc_emails: [], bcc_emails: [] })

          expect(mail.to).to eq(message.content_attributes[:to_emails])
          expect(mail.cc).to eq(message.content_attributes[:cc_emails])
          expect(mail.bcc).to eq(message.content_attributes[:bcc_emails])
        end
      end

      context 'when message is a CSAT survey' do
        let(:csat_message) do
          create(:message, conversation: conversation, account: account, message_type: 'template',
                           content_type: 'input_csat', content: 'How would you rate our support?', sender: agent)
        end

        it 'includes CSAT survey URL in outgoing_content' do
          with_modified_env 'FRONTEND_URL' => 'https://app.chatwoot.com' do
            mail = described_class.email_reply(csat_message).deliver_now
            expect(mail.decoded).to include "https://app.chatwoot.com/survey/responses/#{conversation.uuid}"
          end
        end

        it 'uses outgoing_content for CSAT message body' do
          with_modified_env 'FRONTEND_URL' => 'https://app.chatwoot.com' do
            mail = described_class.email_reply(csat_message).deliver_now
            expect(mail.decoded).to include csat_message.outgoing_content
          end
        end
      end

      context 'with email attachments' do
        it 'includes small attachments as email attachments' do
          message_with_attachment = create(:message, conversation: conversation, account: account, message_type: 'outgoing',
                                                     content: 'Message with small attachment')
          attachment = message_with_attachment.attachments.new(account_id: account.id, file_type: :file)
          attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
          attachment.save!

          mail = described_class.email_reply(message_with_attachment).deliver_now

          # Should be attached to the email
          expect(mail.attachments.map(&:filename).map(&:to_s)).to include('avatar.png')
          # Should not be in large_attachments
          expect(mail.body.encoded).not_to include('Attachments:')
        end

        it 'renders large attachments as links in the email body' do
          message_with_large_attachment = create(:message, conversation: conversation, account: account, message_type: 'outgoing',
                                                           content: 'Message with large attachment')
          attachment = message_with_large_attachment.attachments.new(account_id: account.id, file_type: :file)
          attachment.file.attach(io: Rails.root.join('spec/assets/large_file.pdf').open, filename: 'large_file.pdf', content_type: 'application/pdf')
          attachment.save!

          mail = described_class.email_reply(message_with_large_attachment).deliver_now

          # Should NOT be attached to the email
          expect(mail.attachments.map(&:filename).map(&:to_s)).not_to include('large_file.pdf')
          # Should be rendered as a link in the body
          expect(mail.body.encoded).to include('Attachments:')
          expect(mail.body.encoded).to include('large_file.pdf')
          # Should render a link with large_file.pdf as the link text
          expect(mail.body.encoded).to match(%r{<a [^>]*>large_file\.pdf</a>})
          # Small file should not be rendered as a link in the body
          expect(mail.body.encoded).not_to match(%r{<a [^>]*>avatar\.png</a>})
        end

        it 'handles both small and large attachments correctly' do
          message_with_mixed_attachments = create(:message, conversation: conversation, account: account, message_type: 'outgoing',
                                                            content: 'Message with mixed attachments')

          # Small attachment
          small_attachment = message_with_mixed_attachments.attachments.new(account_id: account.id, file_type: :file)
          small_attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
          small_attachment.save!

          # Large attachment
          large_attachment = message_with_mixed_attachments.attachments.new(account_id: account.id, file_type: :file)
          large_attachment.file.attach(io: Rails.root.join('spec/assets/large_file.pdf').open, filename: 'large_file.pdf',
                                       content_type: 'application/pdf')
          large_attachment.save!

          mail = described_class.email_reply(message_with_mixed_attachments).deliver_now

          # Small file should be attached
          expect(mail.attachments.map(&:filename).map(&:to_s)).to include('avatar.png')
          # Large file should NOT be attached
          expect(mail.attachments.map(&:filename).map(&:to_s)).not_to include('large_file.pdf')

          # Large file should be rendered as a link in the body
          expect(mail.body.encoded).to include('Attachments:')
          expect(mail.body.encoded).to include('large_file.pdf')
          # Should render a link with large_file.pdf as the link text
          expect(mail.body.encoded).to match(%r{<a [^>]*>large_file\.pdf</a>})
          # Small file should not be rendered as a link in the body
          expect(mail.body.encoded).not_to match(%r{<a [^>]*>avatar\.png</a>})
        end
      end

      context 'when the conversation has a subject' do
        before do
          conversation.update!(additional_attributes: { 'mail_subject': 'Mail Subject' })
          create(:message, conversation: conversation, account: account, message_type: 'incoming',
                           content_attributes: { email: { subject: 'Mail Subject' } })
        end

        it 'replies with the conversation subject when the message has no subject' do
          expect(mail.subject).to eq 'Re: Mail Subject'
        end

        it 'uses the subject of the message as is when it has one' do
          message.update!(content_attributes: { email: { subject: 'Refund approved' } })

          expect(mail.subject).to eq 'Refund approved'
        end
      end

      context 'when forwarding an email' do
        let(:forwarded_message) do
          create(:message, conversation: conversation, account: account, message_type: 'incoming',
                           content_attributes: { email: { message_id: 'original@example.com' } })
        end
        let(:forward) do
          create(:message, conversation: conversation, account: account, message_type: 'outgoing', content: 'Forwarding this',
                           content_attributes: { forwarded_message_id: forwarded_message.id, to_emails: ['vendor@example.com'] })
        end
        let(:mail) { described_class.email_reply(forward).deliver_now }

        before do
          conversation.additional_attributes = { 'mail_subject': 'Mail Subject' }
          conversation.save!
        end

        it 'sends to the forward recipients with a forward subject and no threading headers' do
          expect(mail.to).to eq ['vendor@example.com']
          expect(mail.subject).to eq 'Fwd: Mail Subject'
          expect(mail.in_reply_to).to be_nil
          expect(mail.references).to be_nil
        end

        it 'uses the subject of the forwarded message when it has one' do
          forwarded_message.update!(content_attributes: { email: { message_id: 'original@example.com', subject: 'Changed subject' } })

          expect(mail.subject).to eq 'Fwd: Changed subject'
        end

        it 'uses the subject of the forwarded message when the conversation has none' do
          conversation.update!(additional_attributes: {})
          forwarded_message.update!(content_attributes: { email: { message_id: 'original@example.com', subject: 'Later subject' } })

          expect(mail.subject).to eq 'Fwd: Later subject'
        end

        it 'keeps replies from the forward recipient out of the conversation' do
          expect(mail.message_id).to start_with("forward/#{forward.id}@")
          expect(mail.message_id).not_to include(conversation.uuid)
          expect(mail.reply_to).to eq [email_channel.email]
        end

        it 'leaves the forward out of the conversation transcript' do
          forward
          transcript = described_class.conversation_transcript(conversation, 'customer@example.com').deliver_now

          expect(transcript.decoded).not_to include('Forwarding this')
        end
      end

      context 'with custom email content' do
        it 'uses custom HTML content when available and creates multipart email' do
          message_with_custom_content = create(:message,
                                               conversation: conversation,
                                               account: account,
                                               message_type: 'outgoing',
                                               content: 'Regular message content',
                                               content_attributes: {
                                                 email: {
                                                   html_content: {
                                                     reply: '<p>Custom <strong>HTML</strong> content for email</p>'
                                                   },
                                                   text_content: {
                                                     reply: 'Custom text content for email'
                                                   }
                                                 }
                                               })

          mail = described_class.email_reply(message_with_custom_content).deliver_now

          # Check HTML part contains custom HTML content
          html_part = mail.html_part || mail
          expect(html_part.body.encoded).to include('<p>Custom <strong>HTML</strong> content for email</p>')
          expect(html_part.body.encoded).not_to include('Regular message content')

          # Check text part contains custom text content
          text_part = mail.text_part
          if text_part
            expect(text_part.body.encoded).to include('Custom text content for email')
            expect(text_part.body.encoded).not_to include('Regular message content')
          end
        end

        it 'falls back to markdown rendering when custom HTML content is not available' do
          message_without_custom_content = create(:message,
                                                  conversation: conversation,
                                                  account: account,
                                                  message_type: 'outgoing',
                                                  content: 'Regular **markdown** content')

          mail = described_class.email_reply(message_without_custom_content).deliver_now

          html_part = mail.html_part || mail
          expect(html_part.body.encoded).to include('<strong>markdown</strong>')
          expect(html_part.body.encoded).to include('Regular')
        end

        it 'handles empty custom HTML content gracefully' do
          message_with_empty_content = create(:message,
                                              conversation: conversation,
                                              account: account,
                                              message_type: 'outgoing',
                                              content: 'Regular **markdown** content',
                                              content_attributes: {
                                                email: {
                                                  html_content: {
                                                    reply: ''
                                                  }
                                                }
                                              })

          mail = described_class.email_reply(message_with_empty_content).deliver_now

          html_part = mail.html_part || mail
          expect(html_part.body.encoded).to include('<strong>markdown</strong>')
          expect(html_part.body.encoded).to include('Regular')
        end

        it 'handles nil custom HTML content gracefully' do
          message_with_nil_content = create(:message,
                                            conversation: conversation,
                                            account: account,
                                            message_type: 'outgoing',
                                            content: 'Regular **markdown** content',
                                            content_attributes: {
                                              email: {
                                                html_content: {
                                                  reply: nil
                                                }
                                              }
                                            })

          mail = described_class.email_reply(message_with_nil_content).deliver_now

          expect(mail.body.encoded).to include('<strong>markdown</strong>')
          expect(mail.body.encoded).to include('Regular')
        end

        it 'uses custom text content in text part when only text is provided' do
          message_with_text_only = create(:message,
                                          conversation: conversation,
                                          account: account,
                                          message_type: 'outgoing',
                                          content: 'Regular message content',
                                          content_attributes: {
                                            email: {
                                              text_content: {
                                                reply: 'Custom text content only'
                                              }
                                            }
                                          })

          mail = described_class.email_reply(message_with_text_only).deliver_now

          text_part = mail.text_part
          if text_part
            expect(text_part.body.encoded).to include('Custom text content only')
            expect(text_part.body.encoded).not_to include('Regular message content')
          end
        end
      end
    end

    context 'when smtp enabled for email channel' do
      let(:smtp_channel) do
        create(:channel_email, smtp_enabled: true, smtp_address: 'smtp.gmail.com', smtp_port: 587, smtp_login: 'smtp@gmail.com',
                               smtp_password: 'password', smtp_domain: 'smtp.gmail.com', account: account)
      end
      let(:conversation) { create(:conversation, assignee: agent, inbox: smtp_channel.inbox, account: account).reload }
      let(:message) { create(:message, conversation: conversation, account: account, message_type: 'outgoing', content: 'Outgoing Message 2') }

      it 'use smtp mail server' do
        mail = described_class.email_reply(message)
        expect(mail.delivery_method.settings.empty?).to be false
        expect(mail.delivery_method.settings[:address]).to eq 'smtp.gmail.com'
        expect(mail.delivery_method.settings[:port]).to eq 587
        expect(mail.delivery_method.settings[:open_timeout]).to eq 15
        expect(mail.delivery_method.settings[:read_timeout]).to eq 30
      end

      it 'uses configured smtp timeout values' do
        with_modified_env SMTP_OPEN_TIMEOUT: '10', SMTP_READ_TIMEOUT: '30' do
          mail = described_class.email_reply(message)

          expect(mail.delivery_method.settings[:open_timeout]).to eq 10
          expect(mail.delivery_method.settings[:read_timeout]).to eq 30
        end
      end

      it 'uses default smtp timeout values when env values are blank' do
        with_modified_env SMTP_OPEN_TIMEOUT: '', SMTP_READ_TIMEOUT: '' do
          mail = described_class.email_reply(message)

          expect(mail.delivery_method.settings[:open_timeout]).to eq 15
          expect(mail.delivery_method.settings[:read_timeout]).to eq 30
        end
      end

      it 'renders sender name in the from address' do
        mail = described_class.email_reply(message)
        expect(mail['from'].value).to eq "#{message.sender.available_name} from #{smtp_channel.inbox.sanitized_name} <#{smtp_channel.email}>"
      end

      it 'does not deliver through a private smtp host on cloud' do
        allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
        smtp_channel.update!(smtp_address: '10.0.0.5')
        mail = described_class.email_reply(message)

        expect { mail.delivery_method.deliver!(mail.message) }.to raise_error(SafeMailServer::DisallowedAddressError)
      end

      it 'renders sender name even when assignee is not present' do
        conversation.update(assignee_id: nil)
        mail = described_class.email_reply(message)
        expect(mail['from'].value).to eq "#{message.sender.available_name} from #{smtp_channel.inbox.sanitized_name} <#{smtp_channel.email}>"
      end

      it 'renders assignee name in the from address when sender_name not available' do
        message.update(sender_id: nil)
        mail = described_class.email_reply(message)
        expect(mail['from'].value).to eq "#{conversation.assignee.available_name} from #{smtp_channel.inbox.sanitized_name} <#{smtp_channel.email}>"
      end

      it 'renders inbox name as sender and assignee or business_name not present' do
        message.update(sender_id: nil)
        conversation.update(assignee_id: nil)

        mail = described_class.email_reply(message)
        expect(mail['from'].value).to eq "Notifications from #{smtp_channel.inbox.sanitized_name} <#{smtp_channel.email}>"
      end

      context 'when friendly name enabled' do
        before do
          conversation.inbox.update(sender_name_type: 0)
          conversation.inbox.update(business_name: 'Business Name')
        end

        it 'renders sender name as sender and assignee and business_name not present' do
          message.update(sender_id: nil)
          conversation.update(assignee_id: nil)
          conversation.inbox.update(business_name: nil)

          mail = described_class.email_reply(message)

          expect(mail['from'].value).to eq "Notifications from #{conversation.inbox.sanitized_name} <#{smtp_channel.email}>"
        end

        it 'renders sender name as sender and assignee nil and business_name present' do
          message.update(sender_id: nil)
          conversation.update(assignee_id: nil)

          mail = described_class.email_reply(message)

          expect(mail['from'].value).to eq(
            "Notifications from #{conversation.inbox.business_name} <#{smtp_channel.email}>"
          )
        end

        it 'renders sender name as sender nil and assignee and business_name present' do
          message.update(sender_id: nil)
          conversation.update(assignee_id: agent.id)

          mail = described_class.email_reply(message)
          expect(mail['from'].value).to eq "#{agent.available_name} from #{conversation.inbox.business_name} <#{smtp_channel.email}>"
        end

        it 'renders sender name as sender and assignee and business_name present' do
          agent_2 = create(:user, email: 'agent2@example.com', account: account)
          message.update(sender_id: agent_2.id)
          conversation.update(assignee_id: agent.id)

          mail = described_class.email_reply(message)
          expect(mail['from'].value).to eq "#{agent_2.available_name} from #{conversation.inbox.business_name} <#{smtp_channel.email}>"
        end

        it 'uses the sender locale for the friendly name' do
          message.sender.update!(ui_settings: { 'locale' => 'de' })

          mail = described_class.email_reply(message)

          expect(mail['from'].value).to eq "#{message.sender.available_name} von #{conversation.inbox.business_name} <#{smtp_channel.email}>"
        end

        it 'falls back to the account locale when the sender locale is not set' do
          account.update!(locale: :de)

          mail = described_class.email_reply(message)

          expect(mail['from'].value).to eq "#{message.sender.available_name} von #{conversation.inbox.business_name} <#{smtp_channel.email}>"
        end

        it 'uses the account locale when the sender is not a user' do
          account.update!(locale: :de)
          message.update!(sender_id: nil)

          mail = described_class.email_reply(message)

          expect(mail['from'].value).to eq "#{conversation.assignee.available_name} von #{conversation.inbox.business_name} <#{smtp_channel.email}>"
        end
      end

      context 'when friendly name disabled' do
        before do
          conversation.inbox.update(sender_name_type: 1)
          conversation.inbox.update(business_name: 'Business Name')
        end

        it 'renders sender name as business_name not present' do
          message.update(sender_id: nil)
          conversation.update(assignee_id: nil)
          conversation.inbox.update(business_name: nil)

          mail = described_class.email_reply(message)

          expect(mail['from'].value).to eq "#{conversation.inbox.sanitized_name} <#{smtp_channel.email}>"
        end

        it 'renders sender name as business_name present' do
          message.update(sender_id: nil)
          conversation.update(assignee_id: nil)

          mail = described_class.email_reply(message)

          expect(mail['from'].value).to eq "#{conversation.inbox.business_name} <#{smtp_channel.email}>"
        end

        it 'quotes a business_name containing a comma so the sender parses to a single address' do
          conversation.inbox.update(business_name: 'Care Team, Billing')

          mail = described_class.email_reply(message)

          expect(mail['from'].value).to eq "\"Care Team, Billing\" <#{smtp_channel.email}>"
          expect(mail.smtp_envelope_from).to eq smtp_channel.email
        end
      end
    end

    context 'when smtp enabled for microsoft email channel' do
      let(:ms_smtp_channel) do
        create(:channel_email, imap_login: 'smtp@outlook.com',
                               imap_enabled: true, account: account, provider: 'microsoft', provider_config: { access_token: 'access_token' })
      end
      let(:conversation) { create(:conversation, assignee: agent, inbox: ms_smtp_channel.inbox, account: account).reload }
      let(:message) { create(:message, conversation: conversation, account: account, message_type: 'outgoing', content: 'Outgoing Message 2') }

      it 'use smtp mail server' do
        mail = described_class.email_reply(message)
        expect(mail.delivery_method.settings.empty?).to be false
        expect(mail.delivery_method.settings[:address]).to eq 'smtp.office365.com'
        expect(mail.delivery_method.settings[:port]).to eq 587
      end
    end

    context 'when smtp enabled for google email channel' do
      let(:ms_smtp_channel) do
        create(:channel_email, imap_login: 'smtp@gmail.com',
                               imap_enabled: true, account: account, provider: 'google', provider_config: { access_token: 'access_token' })
      end
      let(:conversation) { create(:conversation, assignee: agent, inbox: ms_smtp_channel.inbox, account: account).reload }
      let(:message) { create(:message, conversation: conversation, account: account, message_type: 'outgoing', content: 'Outgoing Message 2') }

      it 'use smtp mail server' do
        mail = described_class.email_reply(message)
        expect(mail.delivery_method.settings.empty?).to be false
        expect(mail.delivery_method.settings[:address]).to eq 'smtp.gmail.com'
        expect(mail.delivery_method.settings[:port]).to eq 587
      end

      it 'uses inbox oauth smtp when global smtp config is unavailable' do
        allow(class_instance).to receive(:smtp_config_set_or_development?).and_return(false)

        mail = described_class.email_reply(message)

        expect(mail).not_to be_nil
        expect(mail.delivery_method.settings[:address]).to eq 'smtp.gmail.com'
        expect(mail.delivery_method.settings[:port]).to eq 587
      end
    end

    context 'when oauth provider is set but imap is disabled' do
      let(:google_channel) do
        create(:channel_email, imap_enabled: false, account: account, provider: 'google', provider_config: { access_token: 'access_token' })
      end
      let(:conversation) { create(:conversation, assignee: agent, inbox: google_channel.inbox, account: account).reload }
      let(:message) { create(:message, conversation: conversation, account: account, message_type: 'outgoing', content: 'Outgoing Message 2') }

      it 'does not build the mail without global smtp' do
        allow(class_instance).to receive(:smtp_config_set_or_development?).and_return(false)

        expect(described_class.email_reply(message).deliver_now).to be_nil
      end
    end

    context 'when smtp disabled for email channel', :test do
      let(:conversation) { create(:conversation, assignee: agent, inbox: email_channel.inbox, account: account).reload }
      let(:message) { create(:message, conversation: conversation, account: account, message_type: 'outgoing', content: 'Outgoing Message 2') }

      it 'use default mail server' do
        mail = described_class.email_reply(message)
        expect(mail.delivery_method.settings).to be_empty
      end
    end

    context 'when custom domain and email is not enabled' do
      let(:inbox) { create(:inbox, account: account) }
      let(:inbox_member) { create(:inbox_member, user: agent, inbox: inbox) }
      let(:conversation) { create(:conversation, assignee: agent, inbox: inbox_member.inbox, account: account) }
      let!(:message) { create(:message, conversation: conversation, account: account) }
      let(:mail) { described_class.reply_with_summary(message.conversation, message.id).deliver_now }
      let(:domain) { account.inbound_email_domain }

      it 'renders the receiver email' do
        expect(mail.to).to eq([message&.conversation&.contact&.email])
      end

      it 'renders the reply to email' do
        expect(mail.reply_to).to eq([message&.conversation&.assignee&.email])
      end

      it 'sets the correct custom message id' do
        expect(mail.message_id).to eq("conversation/#{conversation.uuid}/messages/#{message.id}@#{domain}")
      end

      it 'sets the correct in reply to id' do
        expect(mail.in_reply_to).to eq("account/#{conversation.account.id}/conversation/#{conversation.uuid}@#{domain}")
      end
    end

    context 'when inbox email address is available' do
      let(:inbox) { create(:inbox, account: account, email_address: 'noreply@chatwoot.com') }
      let(:conversation) { create(:conversation, assignee: agent, inbox: inbox, account: account) }
      let!(:message) { create(:message, conversation: conversation, account: account) }
      let(:mail) { described_class.reply_with_summary(message.conversation, message.id).deliver_now }

      it 'set reply to email address as inbox email address' do
        expect(mail.from).to eq([inbox.email_address])
        expect(mail.reply_to).to eq([inbox.email_address])
      end
    end

    context 'when the custom domain emails are enabled' do
      let(:account) { create(:account) }
      let(:conversation) { create(:conversation, assignee: agent, account: account).reload }
      let(:message) { create(:message, message_type: :outgoing, conversation: conversation, account: account, inbox: conversation.inbox) }
      let(:mail) { described_class.reply_with_summary(message.conversation, message.id).deliver_now }

      before do
        account = conversation.account
        account.domain = 'example.com'
        account.support_email = 'support@example.com'
        account.enable_features('inbound_emails')
        account.save!
      end

      it 'sets reply to email to be based on the domain' do
        reply_to_email = "reply+#{message.conversation.uuid}@#{conversation.account.domain}"
        reply_to = "#{message.sender.available_name} from #{conversation.inbox.sanitized_name} <#{reply_to_email}>"
        expect(mail['REPLY-TO'].value).to eq(reply_to)
        expect(mail.reply_to).to eq([reply_to_email])
      end

      it 'sets the from email to be the support email' do
        expect(mail['FROM'].value).to eq("#{conversation.messages.last.sender.available_name} from Inbox <#{conversation.account.support_email}>")
        expect(mail.from).to eq([conversation.account.support_email])
      end

      it 'sets the correct custom message id' do
        expect(mail.message_id).to eq("conversation/#{conversation.uuid}/messages/#{message.id}@#{conversation.account.domain}")
      end

      it 'sets the correct in reply to id' do
        expect(mail.in_reply_to).to eq("account/#{conversation.account.id}/conversation/#{conversation.uuid}@#{conversation.account.domain}")
      end
    end

    context 'when inbound email domain is not enabled' do
      let(:new_account) { create(:account, domain: nil) }
      let!(:email_channel) { create(:channel_email, account: new_account) }
      let!(:inbox) { create(:inbox, channel: email_channel, account: new_account) }
      let(:inbox_member) { create(:inbox_member, user: agent, inbox: inbox) }
      let(:conversation) { create(:conversation, assignee: agent, inbox: inbox_member.inbox, account: new_account) }
      let!(:message) { create(:message, conversation: conversation, account: new_account) }
      let(:mail) { described_class.reply_with_summary(message.conversation, message.id).deliver_now }
      let(:domain) { inbox.channel.email.split('@').last }

      it 'sets the correct custom message id' do
        expect(mail.message_id).to eq("conversation/#{conversation.uuid}/messages/#{message.id}@#{domain}")
      end

      it 'sets the correct in reply to id' do
        expect(mail.in_reply_to).to eq("account/#{conversation.account.id}/conversation/#{conversation.uuid}@#{domain}")
      end

      it 'applies inbox branded email layout to conversation transcript' do
        new_account.enable_features!(:branded_email_templates)
        create(
          :email_template,
          :layout,
          account: new_account,
          inbox: conversation.inbox,
          body: '<html><body>Transcript Brand {{ content_for_layout }}</body></html>'
        )

        transcript = described_class.conversation_transcript(conversation, 'customer@example.com').deliver_now

        expect(transcript.decoded).to include('Transcript Brand')
        expect(transcript.decoded).to include(message.content)
      end
    end

    context 'with a conversation transcript for an email inbox' do
      let(:conversation) { create(:conversation, assignee: agent, inbox: email_channel.inbox, account: account) }
      let(:transcript) { described_class.conversation_transcript(conversation, 'customer@example.com').deliver_now.decoded }

      context 'with an agent reply' do
        let(:inbox) { email_channel.inbox }
        let(:business_name) { inbox.sanitized_business_name }

        before do
          email_channel.update!(verified_for_sending: true)
          create(:message, conversation: conversation, account: account, message_type: 'outgoing', sender: agent, content: 'It ships today.')
        end

        it 'shows the friendly sender instead of the agent email' do
          expect(transcript).to include(CGI.escapeHTML("From: #{agent.available_name} from #{business_name} <#{email_channel.email}>"))
          expect(transcript).not_to include(agent.email)
        end

        it 'shows only the business name when the inbox uses professional sender names' do
          inbox.update!(sender_name_type: :professional)

          expect(transcript).to include("<b>#{business_name}</b>")
          expect(transcript).to include(CGI.escapeHTML("From: #{business_name} <#{email_channel.email}>"))
          expect(transcript).not_to include(agent.available_name)
        end
      end

      it 'leaves the quoted thread out of agent replies saved before the reply box flagged it' do
        create(:message, conversation: conversation, account: account, message_type: 'incoming', content: 'Where is my order?')
        create(:message, conversation: conversation, account: account, message_type: 'outgoing',
                         content: "It ships today.\n\n> On Monday customer wrote:\n>\n> Where is my order?")

        expect(transcript).to include('It ships today.')
        expect(transcript).not_to include('customer wrote:')
        expect(transcript.scan('Where is my order?').size).to eq(1)
      end

      it 'leaves only the appended thread out when the agent also quoted an email' do
        create(:message, conversation: conversation, account: account, message_type: 'outgoing',
                         content_attributes: { email_quote_appended: true },
                         content: "See the terms:\n\n> On Tuesday supplier wrote:\n>\n> Warranty covers 2 years.\n\n" \
                                  "> On Monday customer wrote:\n>\n> Where is my order?")

        expect(transcript).to include('Warranty covers 2 years.')
        expect(transcript).not_to include('Where is my order?')
      end

      it 'keeps a quote the agent wrote when the reply box added no thread' do
        create(:message, conversation: conversation, account: account, message_type: 'outgoing',
                         content_attributes: { email_quote_appended: false },
                         content: "See the terms:\n\n> On Tuesday supplier wrote:\n>\n> Warranty covers 2 years.")

        expect(transcript).to include('supplier wrote:')
        expect(transcript).to include('Warranty covers 2 years.')
      end

      it 'keeps blockquotes the agent wrote' do
        create(:message, conversation: conversation, account: account, message_type: 'outgoing',
                         content: "Here is our policy:\n\n> Returns accepted within 30 days.\n\nI have approved your refund.")

        expect(transcript).to include('Returns accepted within 30 days.')
        expect(transcript).to include('I have approved your refund.')
      end

      it 'keeps quoted lines in customer emails' do
        create(:message, conversation: conversation, account: account, message_type: 'incoming',
                         content: "> Can you share the invoice?\n\nAttached it here.")

        expect(transcript).to include('Can you share the invoice?')
        expect(transcript).to include('Attached it here.')
      end
    end
  end
end
