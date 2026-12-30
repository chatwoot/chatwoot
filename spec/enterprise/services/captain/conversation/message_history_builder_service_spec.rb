require 'rails_helper'

RSpec.describe Captain::Conversation::MessageHistoryBuilderService do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:agent) { create(:user, account: account) }

  def create_message(**attributes)
    create(:message, account: account, inbox: inbox, conversation: conversation, **attributes)
  end

  def history
    described_class.new(conversation: conversation).perform
  end

  it 'identifies each message by its id and creation time' do
    message = create_message(message_type: :incoming, content: 'Hello')

    expect(history).to contain_exactly(
      content: 'Hello', role: 'user', id: message.id, sender_type: 'customer', created_at: message.reload.created_at
    )
  end

  it 'separates people from automated senders in outgoing messages' do
    messages = {
      'human' => create_message(message_type: :outgoing, sender: agent),
      'captain' => create_message(message_type: :outgoing, sender: assistant),
      'bot' => create_message(message_type: :outgoing, sender: create(:agent_bot, account: account)),
      'automation' => create_message(message_type: :outgoing, sender: agent, content_attributes: { automation_rule_id: 1 }),
      'campaign' => create_message(message_type: :outgoing, sender: agent, additional_attributes: { campaign_id: 1 }),
      'system' => create(:message, :bot_message, account: account, inbox: inbox, conversation: conversation)
    }

    expect(history.to_h { |entry| [entry[:id], entry[:sender_type]] }).to eq(messages.to_h { |type, message| [message.id, type] })
  end

  it 'treats a reply sent from the native channel app as human' do
    create(:message, :bot_message, account: account, inbox: inbox, conversation: conversation, content_attributes: { external_echo: true })

    expect(history.pluck(:sender_type)).to eq(['human'])
  end

  it 'marks the resolution boundary as system' do
    create_message(message_type: :activity,
                   content_attributes: { activity: { type: 'conversation_status_changed', status: 'resolved' } })

    expect(history).to contain_exactly(include(content: described_class::RESOLUTION_MARKER, sender_type: 'system'))
  end
end
