require 'rails_helper'

RSpec.describe Conversations::ListPayloadLoader do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:sender) { create(:user, account: account, auto_offline: true) }
  let!(:conversation) { create(:conversation, account: account, inbox: inbox) }

  before do
    Current.account = account
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: sender)
    OnlineStatusTracker.update_presence(account.id, 'User', sender.id)
  end

  after { Current.reset }

  it 'loads the message summaries and then the presence of their senders' do
    allow(OnlineStatusTracker).to receive(:get_presence).and_call_original

    page = described_class.new(Conversation.where(id: conversation.id).to_a).perform
    summary = page.first.message_summary

    expect(summary).to be_a(Conversations::MessageSummaryLoader::LoadedSummary)
    expect(summary.last_message.sender.availability_status).to eq('online')
    expect(OnlineStatusTracker).not_to have_received(:get_presence)
  end
end
