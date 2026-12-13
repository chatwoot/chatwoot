# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AgentNotifications::ConversationNotificationsMailer do
  let(:class_instance) { described_class.new }
  let!(:account) { create(:account) }
  let(:agent) { create(:user, email: 'agent1@example.com', account: account) }
  let(:conversation) { create(:conversation, assignee: agent, account: account) }
  let(:html_name) { '<a href="https://example.com">name</a>' }
  let(:escaped_html_name) { '&lt;a href=&quot;https://example.com&quot;&gt;name&lt;/a&gt;' }
  let(:agent_html_name) { '<b>agent</b>' }
  let(:escaped_agent_html_name) { '&lt;b&gt;agent&lt;/b&gt;' }

  before do
    allow(described_class).to receive(:new).and_return(class_instance)
    allow(class_instance).to receive(:smtp_config_set_or_development?).and_return(true)
  end

  describe 'conversation_creation' do
    let(:mail) { described_class.with(account: account).conversation_creation(conversation, agent, nil).deliver_now }

    it 'renders the subject' do
      expect(mail.subject).to eq("#{agent.available_name}, A new conversation [ID - #{conversation
        .display_id}] has been created in #{conversation.inbox&.sanitized_name}.")
    end

    it 'renders the receiver email' do
      expect(mail.to).to eq([agent.email])
    end

    it 'renders the manage notification preferences footer link' do
      expect(mail.body.encoded).to match('Manage notification preferences')
      expect(mail.body.encoded).to include("/app/accounts/#{account.id}/profile/settings")
    end

    context 'when names contain HTML' do
      before do
        agent.update!(display_name: agent_html_name)
        conversation.inbox.update!(name: html_name)
        conversation.contact.update!(name: html_name)
        create(:message, conversation: conversation, account: account, sender: conversation.contact)
      end

      it 'escapes the agent, inbox and contact names' do
        body = mail.body.decoded

        expect(body).not_to include(html_name)
        expect(body).not_to include(agent_html_name)
        expect(body).to include("Hi #{escaped_agent_html_name}")
        expect(body.scan(escaped_html_name).size).to eq 3
      end
    end

    context 'when a message contains escaped Markdown' do
      before do
        create(:message, conversation: conversation, account: account,
                         content: "See \\[the docs\\]\\(https://example.com/docs\\) \\!\\[\\]\\(https://example.com/p.png\\)\n\nSecond paragraph")
      end

      it 'renders the message as text' do
        body = mail.body.decoded

        expect(body).not_to include('<a href="https://example.com/docs"')
        expect(body).not_to include('<img')
        expect(body).to include('<p>See [the docs](https://example.com/docs) ![](https://example.com/p.png)</p>')
        expect(body).to include('<p>Second paragraph</p>')
      end
    end
  end

  describe 'conversation_assignment' do
    let(:mail) { described_class.with(account: account).conversation_assignment(conversation, agent, nil).deliver_now }

    it 'renders the subject' do
      expect(mail.subject).to eq("#{agent.available_name}, A new conversation [ID - #{conversation.display_id}] has been assigned to you.")
    end

    it 'renders the receiver email' do
      expect(mail.to).to eq([agent.email])
    end

    it 'escapes the agent and contact names' do
      agent.update!(display_name: agent_html_name)
      conversation.contact.update!(name: html_name)
      create(:message, conversation: conversation, account: account, sender: conversation.contact)

      body = mail.body.decoded

      expect(body).not_to include(html_name)
      expect(body).not_to include(agent_html_name)
      expect(body).to include("Hi #{escaped_agent_html_name},")
      expect(body).to include(escaped_html_name)
    end
  end

  describe 'conversation_mention' do
    let(:contact) { create(:contact, name: nil, account: account) }
    let(:another_agent) { create(:user, email: 'agent2@example.com', account: account) }
    let(:message) { create(:message, conversation: conversation, account: account, sender: another_agent) }
    let(:mail) { described_class.with(account: account).conversation_mention(conversation, agent, message).deliver_now }
    let(:contact_inbox) { create(:contact_inbox, account: account, inbox: conversation.inbox) }

    before do
      create(:message, conversation: conversation, account: account, sender: contact)
      create(:message, conversation: conversation, account: account, sender: contact)
      create(:message, conversation: conversation, account: account, sender: contact)
    end

    it 'renders the subject' do
      expect(mail.subject).to eq("#{agent.available_name}, You have been mentioned in conversation [ID - #{conversation.display_id}]")
    end

    it 'renders the receiver email' do
      expect(mail.to).to eq([agent.email])
    end

    it 'renders the senders name' do
      expect(mail.body.encoded).to include("You've been mentioned in a conversation. <b>#{CGI.escapeHTML(another_agent.display_name)}</b> wrote:")
    end

    it 'escapes the agent, sender and contact names' do
      agent.update!(display_name: agent_html_name)
      another_agent.update!(display_name: html_name)
      conversation.contact.update!(name: html_name)

      body = mail.body.decoded

      expect(body).not_to include(html_name)
      expect(body).not_to include(agent_html_name)
      expect(body).to include("Hi #{escaped_agent_html_name},")
      expect(body).to include("<b>#{escaped_html_name}</b> wrote:")
      expect(body.scan(escaped_html_name).size).to eq 5
    end

    it 'renders escaped Markdown in the mentioning message as text' do
      message.update!(content: '\\[the docs\\]\\(https://example.com/docs\\)')

      body = mail.body.decoded

      expect(body).not_to include('<a href="https://example.com/docs"')
      expect(body).to include('<p>[the docs](https://example.com/docs)</p>')
    end

    it 'renders Customer if contacts name not available in the conversation' do
      expect(contact.name).to be_nil
      expect(conversation.recent_messages).not_to be_empty
      expect(mail.body.encoded).to match('Incoming Message')
    end
  end

  describe 'assigned_conversation_new_message' do
    let(:message) { create(:message, conversation: conversation, account: account) }
    let(:mail) { described_class.with(account: account).assigned_conversation_new_message(conversation, agent, message).deliver_now }

    it 'renders the subject' do
      expect(mail.subject).to eq("#{agent.available_name}, New message in your assigned conversation [ID - #{message.conversation.display_id}].")
    end

    it 'renders the receiver email' do
      expect(mail.to).to eq([agent.email])
    end

    it 'will not send email if agent is online' do
      OnlineStatusTracker.update_presence(conversation.account.id, 'User', agent.id)
      expect(mail).to be_nil
    end

    it 'escapes the agent name' do
      agent.update!(display_name: agent_html_name)

      expect(mail.body.decoded).to include("Hi #{escaped_agent_html_name},")
    end
  end

  describe 'participating_conversation_new_message' do
    let(:message) { create(:message, conversation: conversation, account: account) }
    let(:mail) { described_class.with(account: account).participating_conversation_new_message(conversation, agent, message).deliver_now }

    it 'renders the subject' do
      expect(mail.subject).to eq("#{agent.available_name}, New message in your participating conversation [ID - #{message.conversation.display_id}].")
    end

    it 'renders the receiver email' do
      expect(mail.to).to eq([agent.email])
    end

    it 'will not send email if agent is online' do
      OnlineStatusTracker.update_presence(conversation.account.id, 'User', agent.id)
      expect(mail).to be_nil
    end

    it 'escapes the agent name' do
      agent.update!(display_name: agent_html_name)

      expect(mail.body.decoded).to include("Hi #{escaped_agent_html_name},")
    end
  end
end
