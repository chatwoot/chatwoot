require 'rails_helper'

RSpec.describe LlmFormatter::ConversationLlmFormatter do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:formatter) { described_class.new(conversation) }

  describe '#format' do
    context 'when conversation has no messages' do
      it 'returns basic conversation info with no messages' do
        expected_output = [
          "Conversation ID: ##{conversation.display_id}",
          "Channel: #{conversation.inbox.channel.name}",
          "Created At: #{conversation.created_at}",
          'Message History:',
          'No messages in this conversation'
        ].join("\n")

        expect(formatter.format).to eq(expected_output)
      end
    end

    context 'when conversation has messages' do
      it 'formats messages in chronological order with sender labels' do
        create(
          :message,
          conversation: conversation,
          message_type: 'incoming',
          content: 'Hello, I need help'
        )

        create(
          :message,
          :bot_message,
          conversation: conversation,
          message_type: 'outgoing',
          content: 'Thanks for reaching out, an agent will reach out to you soon'
        )

        create(
          :message,
          conversation: conversation,
          message_type: 'outgoing',
          content: 'How can I assist you today?'
        )

        expected_output = [
          "Conversation ID: ##{conversation.display_id}",
          "Channel: #{conversation.inbox.channel.name}",
          "Created At: #{conversation.created_at}",
          'Message History:',
          'User: Hello, I need help',
          'Bot: Thanks for reaching out, an agent will reach out to you soon',
          'Support Agent: How can I assist you today?',
          ''
        ].join("\n")

        expect(formatter.format).to eq(expected_output)
      end

      it 'labels outgoing external echoes as Support Agent in the transcript and timing summary' do
        create(:message, conversation: conversation, message_type: :incoming, content: 'Can you check?', created_at: 20.minutes.ago)
        create(:message, conversation: conversation, message_type: :outgoing, sender: nil,
                         content: 'Replied from native app', content_attributes: { external_echo: true }, created_at: 5.minutes.ago)

        output = formatter.format(include_timestamps: true)

        expect(output).to include('Latest Message: from Support Agent, 5 minutes ago')
        expect(output).to include('Support Agent: Replied from native app')
        expect(output).not_to include('Bot: Replied from native app')
      end

      it 'keeps failed outgoing messages by default for callers that do not exclude them' do
        create(:message, conversation: conversation, message_type: :incoming, content: 'Still waiting', created_at: 20.minutes.ago)
        create(:message, conversation: conversation, message_type: :outgoing, status: :failed,
                         content: 'Unsent reply', created_at: 5.minutes.ago)

        output = formatter.format

        expect(output).to include('Support Agent: Unsent reply')
      end

      it 'ignores failed outgoing messages in both the transcript and timing summary when requested' do
        create(:message, conversation: conversation, message_type: :incoming, content: 'Still waiting', created_at: 20.minutes.ago)
        create(:message, conversation: conversation, message_type: :outgoing, status: :failed,
                         content: 'Unsent reply', created_at: 5.minutes.ago)

        output = formatter.format(include_timestamps: true, exclude_failed_messages: true)

        expect(output).to include('Latest Message: from User, 20 minutes ago')
        expect(output).not_to include('Unsent reply')
      end

      it 'labels campaign broadcasts with a user sender as Bot in timed transcripts' do
        agent = create(:user, account: account)
        create(:message, conversation: conversation, message_type: :incoming, content: 'Hello', created_at: 20.minutes.ago)
        create(:message, conversation: conversation, message_type: :outgoing, sender: agent,
                         content: 'Promo blast', additional_attributes: { campaign_id: 42 }, created_at: 5.minutes.ago)

        output = formatter.format(include_timestamps: true, exclude_failed_messages: true)

        expect(output).to include('Latest Message: from Bot, 5 minutes ago')
        expect(output).to include('Bot: Promo blast')
      end
    end

    context 'when include_contact_details is true' do
      it 'includes contact details' do
        expected_output = [
          "Conversation ID: ##{conversation.display_id}",
          "Channel: #{conversation.inbox.channel.name}",
          "Created At: #{conversation.created_at}",
          'Message History:',
          'No messages in this conversation',
          "Contact Details: #{conversation.contact.to_llm_text}"
        ].join("\n")

        expect(formatter.format(include_contact_details: true)).to eq(expected_output)
      end
    end

    context 'when conversation has custom attributes' do
      it 'includes formatted custom attributes in the output' do
        create(
          :custom_attribute_definition,
          account: account,
          attribute_display_name: 'Order ID',
          attribute_key: 'order_id',
          attribute_model: :conversation_attribute
        )

        conversation.update(custom_attributes: { 'order_id' => '12345' })

        expected_output = [
          "Conversation ID: ##{conversation.display_id}",
          "Channel: #{conversation.inbox.channel.name}",
          "Created At: #{conversation.created_at}",
          'Message History:',
          'No messages in this conversation',
          'Conversation Attributes:',
          'Order ID: 12345'
        ].join("\n")

        expect(formatter.format).to eq(expected_output)
      end
    end
  end
end
