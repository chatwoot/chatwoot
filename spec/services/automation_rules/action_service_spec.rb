require 'rails_helper'

RSpec.describe AutomationRules::ActionService do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account) }
  let(:conversation) { create(:conversation, account: account) }
  let!(:rule) do
    create(:automation_rule, account: account,
                             actions: [
                               { action_name: 'send_webhook_event', action_params: ['https://example.com'] },
                               { action_name: 'send_message', action_params: { message: 'Hello' } }
                             ])
  end

  describe 'attachment authorization for stored actions' do
    before do
      rule.files.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
    end

    it 'only sends rule files when stored actions also reference another account attachment' do
      foreign_message = create(:message, :with_attachment)
      foreign_blob = foreign_message.attachments.first.file.blob
      own_blob = rule.files.first.blob
      rule.update!(actions: [{ action_name: 'send_attachment', action_params: [own_blob.id, foreign_blob.id] }])

      described_class.new(rule, account, conversation).perform

      expect(conversation.messages.last.attachments.map { |attachment| attachment.file.blob_id }).to eq([own_blob.id])
    end

    it 'does not send another account attachment when no requested blob belongs to the rule' do
      foreign_message = create(:message, :with_attachment)
      foreign_blob = foreign_message.attachments.first.file.blob
      rule.update!(actions: [{ action_name: 'send_attachment', action_params: [foreign_blob.id] }])

      expect { described_class.new(rule, account, conversation).perform }.not_to change(conversation.messages, :count)
    end

    it 'does not send files belonging to another rule in the same account' do
      other_rule = create(:automation_rule, account: account)
      other_rule.files.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      rule.update!(actions: [{ action_name: 'send_attachment', action_params: [other_rule.files.first.blob_id] }])

      expect { described_class.new(rule, account, conversation).perform }.not_to change(conversation.messages, :count)
    end
  end

  describe '#perform' do
    context 'when actions are defined in the rule' do
      it 'will call the actions' do
        expect(Messages::MessageBuilder).to receive(:new)
        expect(WebhookJob).to receive(:perform_later)
        described_class.new(rule, account, conversation).perform
      end
    end

    describe '#perform with send_attachment action' do
      let(:message_builder) { double }

      before do
        allow(Messages::MessageBuilder).to receive(:new).and_return(message_builder)
        rule.actions.delete_if { |a| a['action_name'] == 'send_message' }
        rule.files.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
        rule.save!
        rule.actions << { action_name: 'send_attachment', action_params: [rule.files.first.blob_id] }
      end

      it 'will send attachment' do
        expect(message_builder).to receive(:perform)
        described_class.new(rule, account, conversation).perform
      end

      it 'will not send attachment is conversation is a tweet' do
        twitter_inbox = create(:inbox, channel: create(:channel_twitter_profile, account: account))
        conversation = create(:conversation, inbox: twitter_inbox, additional_attributes: { type: 'tweet' })
        expect(message_builder).not_to receive(:perform)
        described_class.new(rule, account, conversation).perform
      end
    end

    describe '#perform with send_webhook_event action' do
      it 'will send webhook event' do
        expect(rule.actions.pluck('action_name')).to include('send_webhook_event')
        expect(WebhookJob).to receive(:perform_later)
        described_class.new(rule, account, conversation).perform
      end

      context 'with a triggering message' do
        before { rule.actions.delete_if { |a| a['action_name'] == 'send_message' } }

        it 'embeds the triggering message, not whatever is currently last in the conversation' do
          triggering_message = create(:message, account: account, conversation: conversation, content: 'first')
          # AutomationRuleListener dispatches message_created asynchronously (AsyncDispatcher ->
          # EventDispatcherJob), so by the time this rule's ActionService actually runs, a later
          # message can already exist -- e.g. a macro sending several messages back to back.
          create(:message, account: account, conversation: conversation, content: 'second, created after the rule fired')

          payload = nil
          allow(WebhookJob).to receive(:perform_later) { |_url, sent_payload| payload = sent_payload }

          described_class.new(rule, account, conversation, message: triggering_message).perform

          expect(payload[:messages].first[:id]).to eq(triggering_message.id)
          expect(payload[:messages].first[:content]).to eq('first')
        end
      end

      context 'without a triggering message (conversation-level rule)' do
        before { rule.actions.delete_if { |a| a['action_name'] == 'send_message' } }

        it 'falls back to the conversation current last message, unchanged from before' do
          last_message = create(:message, account: account, conversation: conversation, content: 'only message')

          payload = nil
          allow(WebhookJob).to receive(:perform_later) { |_url, sent_payload| payload = sent_payload }

          described_class.new(rule, account, conversation).perform

          expect(payload[:messages].first[:id]).to eq(last_message.id)
        end
      end
    end

    describe '#perform with send_message action' do
      let(:message_builder) { double }

      before do
        allow(Messages::MessageBuilder).to receive(:new).and_return(message_builder)
      end

      it 'will send message' do
        expect(rule.actions.pluck('action_name')).to include('send_message')
        expect(message_builder).to receive(:perform)
        described_class.new(rule, account, conversation).perform
      end

      it 'will not send message if conversation is a tweet' do
        expect(rule.actions.pluck('action_name')).to include('send_message')
        twitter_inbox = create(:inbox, channel: create(:channel_twitter_profile, account: account))
        conversation = create(:conversation, inbox: twitter_inbox, additional_attributes: { type: 'tweet' })
        expect(message_builder).not_to receive(:perform)
        described_class.new(rule, account, conversation).perform
      end
    end

    describe '#perform with send_email_to_team action' do
      let!(:team) { create(:team, account: account) }

      before do
        rule.actions << { action_name: 'send_email_to_team', action_params: [{ team_ids: [team.id], message: 'Hello' }] }
      end

      it 'will send email to team' do
        expect(TeamNotifications::AutomationNotificationMailer).to receive(:conversation_creation).with(conversation, team, 'Hello').and_call_original
        described_class.new(rule, account, conversation).perform
      end
    end

    describe 'team ownership for stored email actions' do
      let(:foreign_team) { create(:team) }

      before do
        allow(account).to receive(:within_email_rate_limit?).and_return(true)
      end

      it 'does not email another account team from an existing rule' do
        rule.update!(actions: [{ action_name: 'send_email_to_team', action_params: [{ team_ids: [foreign_team.id], message: 'Hello' }] }])
        expect(TeamNotifications::AutomationNotificationMailer).not_to receive(:conversation_creation)
        expect(account).not_to receive(:increment_email_sent_count)

        described_class.new(rule.reload, account, conversation).perform
      end

      it 'only emails own teams when stored ids span accounts' do
        own_team = create(:team, account: account)
        rule.update!(actions: [{ action_name: 'send_email_to_team',
                                 action_params: [{ team_ids: [own_team.id, foreign_team.id], message: 'Hello' }] }])
        delivery = instance_double(ActionMailer::MessageDelivery, deliver_now: true)
        expect(TeamNotifications::AutomationNotificationMailer).to receive(:conversation_creation)
          .with(conversation, own_team, 'Hello').once.and_return(delivery)
        expect(account).to receive(:increment_email_sent_count).once

        described_class.new(rule.reload, account, conversation).perform
      end

      it 'stops before emailing when the account limit is exhausted' do
        own_team = create(:team, account: account)
        rule.update!(actions: [{ action_name: 'send_email_to_team', action_params: [{ team_ids: [own_team.id], message: 'Hello' }] }])
        allow(account).to receive(:within_email_rate_limit?).and_return(false)
        expect(TeamNotifications::AutomationNotificationMailer).not_to receive(:conversation_creation)
        expect(account).not_to receive(:increment_email_sent_count)

        described_class.new(rule.reload, account, conversation).perform
      end
    end

    describe '#perform with remove assignment actions' do
      let!(:team) { create(:team, account: account) }

      before do
        conversation.update!(assignee: agent, team: team)
        rule.actions = [
          { action_name: 'remove_assigned_agent', action_params: [] },
          { action_name: 'remove_assigned_team', action_params: [] }
        ]
        rule.save!
      end

      it 'removes assignee and team from the conversation' do
        described_class.new(rule, account, conversation).perform

        expect(conversation.reload.assignee).to be_nil
        expect(conversation.team).to be_nil
      end
    end

    describe '#perform with send_email_transcript action' do
      before do
        allow(account).to receive(:email_transcript_enabled?).and_return(true)
        allow(account).to receive(:within_email_rate_limit?).and_return(true)
        allow(account).to receive(:increment_email_sent_count).and_return(true)
        rule.actions << { action_name: 'send_email_transcript', action_params: ['contact@example.com, agent@example.com,agent1@example.com'] }
        rule.save
      end

      it 'will send email to transcript to action params emails' do
        mailer = double
        allow(ConversationReplyMailer).to receive(:with).and_return(mailer)
        allow(mailer).to receive(:conversation_transcript).with(conversation, 'contact@example.com')
        allow(mailer).to receive(:conversation_transcript).with(conversation, 'agent@example.com')
        allow(mailer).to receive(:conversation_transcript).with(conversation, 'agent1@example.com')

        described_class.new(rule, account, conversation).perform
        expect(mailer).to have_received(:conversation_transcript).exactly(3).times
      end

      it 'will send email to transcript to contacts' do
        rule.actions = [{ action_name: 'send_email_transcript', action_params: ['{{contact.email}}'] }]
        rule.save

        mailer = double
        allow(ConversationReplyMailer).to receive(:with).and_return(mailer)
        allow(mailer).to receive(:conversation_transcript).with(conversation, conversation.contact.email)

        described_class.new(rule.reload, account, conversation).perform
        expect(mailer).to have_received(:conversation_transcript).exactly(1).times
      end
    end

    describe '#perform with add_label action' do
      before do
        rule.actions << { action_name: 'add_label', action_params: %w[bug feature] }
        rule.save
      end

      it 'will add labels to conversation' do
        described_class.new(rule, account, conversation).perform
        expect(conversation.reload.label_list).to include('bug', 'feature')
      end

      it 'will not duplicate existing labels' do
        conversation.add_labels(['bug'])
        described_class.new(rule, account, conversation).perform
        expect(conversation.reload.label_list.count('bug')).to eq(1)
        expect(conversation.reload.label_list).to include('feature')
      end
    end

    describe '#perform with remove_label action' do
      before do
        conversation.add_labels(%w[bug feature support])
        rule.actions << { action_name: 'remove_label', action_params: %w[bug feature] }
        rule.save
      end

      it 'will remove specified labels from conversation' do
        described_class.new(rule, account, conversation).perform
        expect(conversation.reload.label_list).not_to include('bug', 'feature')
        expect(conversation.reload.label_list).to include('support')
      end

      it 'will not fail if labels do not exist on conversation' do
        conversation.update_labels(['support']) # Remove bug and feature first
        expect { described_class.new(rule, account, conversation).perform }.not_to raise_error
        expect(conversation.reload.label_list).to include('support')
      end
    end

    describe '#perform with add_private_note action' do
      let(:message_builder) { double }

      before do
        allow(Messages::MessageBuilder).to receive(:new).and_return(message_builder)
        rule.actions.delete_if { |a| a['action_name'] == 'send_message' }
        rule.actions << { action_name: 'add_private_note', action_params: ['Note'] }
      end

      it 'will add private note' do
        expect(message_builder).to receive(:perform)
        described_class.new(rule, account, conversation).perform
      end

      it 'will not add note if conversation is a tweet' do
        twitter_inbox = create(:inbox, channel: create(:channel_twitter_profile, account: account))
        conversation = create(:conversation, inbox: twitter_inbox, additional_attributes: { type: 'tweet' })
        expect(message_builder).not_to receive(:perform)
        described_class.new(rule, account, conversation).perform
      end
    end

    describe '#perform with assign_agent action' do
      before do
        create(:inbox_member, inbox: conversation.inbox, user: agent)
        rule.actions << { action_name: 'assign_agent', action_params: ['last_responding_agent'] }
      end

      it 'assigns the conversation to the last responding agent' do
        create(:message, message_type: :outgoing, account: account,
                         inbox: conversation.inbox, conversation: conversation, sender: agent)

        described_class.new(rule, account, conversation).perform

        expect(conversation.reload.assignee).to eq(agent)
      end
    end
  end

  describe '#perform with send_whatsapp_template action' do
    let(:whatsapp_channel) { create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false) }
    let(:contact) { create(:contact, account: account, name: 'Ana') }
    let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: whatsapp_channel.inbox, source_id: '123456789') }
    let(:whatsapp_conversation) do
      create(:conversation, account: account, inbox: whatsapp_channel.inbox, contact: contact, contact_inbox: contact_inbox)
    end
    let(:template_rule) do
      create(:automation_rule, account: account, actions: [{
               action_name: 'send_whatsapp_template',
               action_params: [{
                 inbox_id: whatsapp_channel.inbox.id,
                 content: 'Hello {{name}},  Your support ticket with ID: #{{ticket_id}} has been updated by the support agent.',
                 template_params: {
                   name: 'ticket_status_updated', namespace: '23423423_2342423_324234234_2343224', category: 'UTILITY', language: 'en',
                   processed_params: { body: { name: '{{contact.name}}', ticket_id: '42' } }
                 }
               }]
             }])
    end

    it 'adds the template to the conversation with its values rendered for the contact' do
      described_class.new(template_rule, account, whatsapp_conversation).perform

      message = whatsapp_conversation.messages.last
      expect(message.content).to eq('Hello Ana,  Your support ticket with ID: #42 has been updated by the support agent.')
      expect(message.content_attributes['automation_rule_id']).to eq(template_rule.id)
      expect(message.additional_attributes['template_params']).to include(
        'name' => 'ticket_status_updated', 'language' => 'en', 'content_mode' => 'rendered',
        'processed_params' => { 'body' => { 'name' => 'Ana', 'ticket_id' => '42' } }
      )
    end

    it 'skips conversations outside the template inbox' do
      expect { described_class.new(template_rule, account, conversation).perform }.not_to change(Message, :count)
    end

    it 'skips the send when a value renders blank for the contact' do
      contact.update!(email: nil)
      template_rule.reload.actions[0]['action_params'][0]['template_params']['processed_params']['body']['name'] = '{{contact.email}}'
      template_rule.save!

      expect { described_class.new(template_rule, account, whatsapp_conversation).perform }.not_to change(Message, :count)
    end
  end
end
