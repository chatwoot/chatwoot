require 'rails_helper'

RSpec.describe Captain::ReplyDraftStore do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:store) { described_class.new(conversation: conversation, user: user) }

  describe '#waiting_customer_message' do
    it 'is the latest customer message when the conversation is waiting on an agent' do
      create(:message, conversation: conversation, account: account, message_type: :incoming)
      latest_message = create(:message, conversation: conversation, account: account, message_type: :incoming)

      expect(store.waiting_customer_message).to eq(latest_message)
    end

    it 'ignores private notes, activity and template messages after the customer message' do
      customer_message = create(:message, conversation: conversation, account: account, message_type: :incoming)
      create(:message, conversation: conversation, account: account, message_type: :outgoing, private: true)
      create(:message, conversation: conversation, account: account, message_type: :activity)
      create(:message, conversation: conversation, account: account, message_type: :template)

      expect(store.waiting_customer_message).to eq(customer_message)
    end

    it 'is empty when an agent replied last' do
      create(:message, conversation: conversation, account: account, message_type: :incoming)
      create(:message, conversation: conversation, account: account, message_type: :outgoing)

      expect(store.waiting_customer_message).to be_nil
    end
  end

  describe 'the draft for one customer message' do
    let(:result) { { message: 'Draft', note_for_agent: 'Check first.', follow_up_context: { event_name: 'reply_suggestion' }, usage: { total: 10 } } }

    it 'lets only the first request start the draft' do
      expect(store.start(42, 'req-1')).to be_truthy
      expect(store.start(42, 'req-2')).to be_falsey
      expect(store.read(42)).to eq(status: 'pending', request_id: 'req-1')
    end

    it 'keeps only the draft fields, for the message it was written for' do
      store.start(42, 'req-1')
      store.write(42, result)

      expect(store.read(42)).to eq(
        status: 'ready', draft: { message: 'Draft', note_for_agent: 'Check first.', follow_up_context: { event_name: 'reply_suggestion' } }
      )
      expect(store.read(43)).to be_nil
    end

    it 'does not start again once the agent used or dismissed the draft' do
      store.write(42, result)
      store.mark_handled(42)

      expect(store.start(42, 'req-2')).to be_falsey
      expect(store.read(42)).to eq(status: 'handled')
    end

    it 'keeps each agent to their own draft' do
      store.write(42, result)
      other_agent_store = described_class.new(conversation: conversation, user: create(:user, account: account))

      expect(other_agent_store.read(42)).to be_nil
    end
  end
end
