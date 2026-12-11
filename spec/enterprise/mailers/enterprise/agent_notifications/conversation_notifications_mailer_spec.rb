require 'rails_helper'

# rails helper is using infer filetype to detect rspec type
# so we need to include type: :mailer to make this test work in enterprise namespace
RSpec.describe AgentNotifications::ConversationNotificationsMailer, type: :mailer do
  let(:class_instance) { described_class.new }
  let!(:account) { create(:account) }
  let(:agent) { create(:user, email: 'agent1@example.com', account: account) }
  let(:conversation) { create(:conversation, assignee: agent, account: account) }
  let(:html_name) { '<a href="https://example.com">name</a>' }
  let(:escaped_html_name) { '&lt;a href=&quot;https://example.com&quot;&gt;name&lt;/a&gt;' }

  before do
    allow(described_class).to receive(:new).and_return(class_instance)
    allow(class_instance).to receive(:smtp_config_set_or_development?).and_return(true)
  end

  describe 'sla_missed_first_response' do
    let(:sla_policy) { create(:sla_policy, account: account) }
    let(:mail) { described_class.with(account: account).sla_missed_first_response(conversation, agent, sla_policy).deliver_now }

    it 'renders the subject' do
      expect(mail.subject).to eq("Conversation [ID - #{conversation.display_id}] missed SLA for first response")
    end

    it 'renders the receiver email' do
      expect(mail.to).to eq([agent.email])
    end

    it 'escapes the agent, inbox and policy names' do
      agent.update!(display_name: html_name)
      conversation.inbox.update!(name: html_name)
      sla_policy.update!(name: html_name)

      body = mail.body.decoded

      expect(body).not_to include(html_name)
      expect(body.scan(escaped_html_name).size).to eq 3
    end
  end

  describe 'voice_call_missed' do
    let(:message) { create(:message, account: account, conversation: conversation, content_type: 'voice_call') }
    let(:mail) { described_class.with(account: account).voice_call_missed(conversation, agent, message).deliver_now }

    it 'renders the subject' do
      expect(mail.subject).to eq("#{agent.available_name}, Missed call from #{conversation.contact.name} in #{conversation.inbox.name}")
    end

    it 'renders the receiver email' do
      expect(mail.to).to eq([agent.email])
    end

    it 'escapes the agent, contact and inbox names' do
      agent.update!(display_name: html_name)
      conversation.contact.update!(name: html_name)
      conversation.inbox.update!(name: html_name)

      body = mail.body.decoded

      expect(body).not_to include(html_name)
      expect(body.scan(escaped_html_name).size).to eq 3
    end
  end

  describe 'sla_missed_next_response' do
    let(:sla_policy) { create(:sla_policy, account: account) }
    let(:mail) { described_class.with(account: account).sla_missed_next_response(conversation, agent, sla_policy).deliver_now }

    it 'renders the subject' do
      expect(mail.subject).to eq("Conversation [ID - #{conversation.display_id}] missed SLA for next response")
    end

    it 'renders the receiver email' do
      expect(mail.to).to eq([agent.email])
    end

    it 'escapes the agent, inbox and policy names' do
      agent.update!(display_name: html_name)
      conversation.inbox.update!(name: html_name)
      sla_policy.update!(name: html_name)

      body = mail.body.decoded

      expect(body).not_to include(html_name)
      expect(body.scan(escaped_html_name).size).to eq 3
    end
  end

  describe 'sla_missed_resolution' do
    let(:sla_policy) { create(:sla_policy, account: account) }
    let(:mail) { described_class.with(account: account).sla_missed_resolution(conversation, agent, sla_policy).deliver_now }

    it 'renders the subject' do
      expect(mail.subject).to eq("Conversation [ID - #{conversation.display_id}] missed SLA for resolution time")
    end

    it 'renders the receiver email' do
      expect(mail.to).to eq([agent.email])
    end

    it 'escapes the agent, inbox and policy names' do
      agent.update!(display_name: html_name)
      conversation.inbox.update!(name: html_name)
      sla_policy.update!(name: html_name)

      body = mail.body.decoded

      expect(body).not_to include(html_name)
      expect(body.scan(escaped_html_name).size).to eq 3
    end
  end
end
