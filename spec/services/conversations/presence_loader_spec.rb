require 'rails_helper'

RSpec.describe Conversations::PresenceLoader do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:assignee) { create(:user, account: account, auto_offline: true) }
  let(:sender) { create(:user, account: account, auto_offline: true) }
  let(:always_available) { create(:user, account: account, auto_offline: false) }
  let(:online_contact) { create(:contact, account: account) }
  let(:offline_contact) { create(:contact, account: account) }
  let!(:assigned) { create(:conversation, account: account, inbox: inbox, contact: online_contact, assignee: assignee) }
  let!(:replied) { create(:conversation, account: account, inbox: inbox, contact: offline_contact, assignee: always_available) }

  def load_page
    page = Conversation.where(id: [assigned.id, replied.id]).includes(:contact, :assignee).order(:id).to_a
    described_class.new(Conversations::MessageSummaryLoader.new(page).perform).perform
  end

  def shown_statuses(page)
    page.flat_map do |conversation|
      senders = [conversation.message_summary.last_message&.sender].grep(User)
      [conversation.contact.availability_status, conversation.assignee.availability_status, *senders.map(&:availability_status)]
    end
  end

  before do
    Current.account = account
    create(:message, account: account, inbox: inbox, conversation: replied, message_type: :outgoing, sender: sender)
    OnlineStatusTracker.update_presence(account.id, 'Contact', online_contact.id)
    OnlineStatusTracker.update_presence(account.id, 'User', assignee.id)
    OnlineStatusTracker.set_status(account.id, assignee.id, 'busy')
  end

  after { Current.reset }

  it 'shows the same statuses as reading each one from Redis' do
    expected = shown_statuses(Conversation.where(id: [assigned.id, replied.id]).order(:id).to_a)

    expect(shown_statuses(load_page)).to eq(expected)
    expect(expected).to eq(%w[online busy offline online offline])
  end

  it 'reads Redis once for the page' do
    allow(Redis::Alfred).to receive(:pipelined).and_call_original
    allow(OnlineStatusTracker).to receive(:get_presence).and_call_original
    allow(OnlineStatusTracker).to receive(:get_status).and_call_original

    shown_statuses(load_page)

    expect(Redis::Alfred).to have_received(:pipelined).once
    expect(OnlineStatusTracker).not_to have_received(:get_presence)
    expect(OnlineStatusTracker).not_to have_received(:get_status)
  end

  it 'does not read Redis when nothing on the page needs presence' do
    allow(Redis::Alfred).to receive(:pipelined)

    expect(described_class.new([]).perform).to eq([])
    expect(Redis::Alfred).not_to have_received(:pipelined)
  end
end
