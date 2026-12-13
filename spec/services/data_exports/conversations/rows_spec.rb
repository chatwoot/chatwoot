require 'rails_helper'

RSpec.describe DataExports::Conversations::Rows do
  let(:account) { create(:account) }
  let(:thread) { create(:conversation, account: account) }
  let(:other_thread) { create(:conversation, account: account) }
  let(:columns) { %w[conversation_display_id contact_id avg_next_response_time_seconds resolution_time_seconds] }

  it 'keeps input order, counts each conversation once and distinguishes missing and zero' do
    [120, 480].each { |seconds| account.reporting_events.create!(conversation: thread, name: 'reply_time', value: seconds) }
    [40, 50].each do |seconds|
      account.reporting_events.create!(conversation: thread, name: 'conversation_resolved', value: seconds,
                                       event_end_time: thread.created_at + seconds)
    end
    account.reporting_events.create!(conversation: other_thread, name: 'reply_time', value: 0)
    rows = described_class.new(account: account, columns: columns).for_ids([other_thread.id, thread.id])
    expect(rows.pluck('contact_id')).to eq([other_thread.contact_id, thread.contact_id])
    expect(rows.pluck('avg_next_response_time_seconds')).to eq([0, 300])
    expect(rows.pluck('resolution_time_seconds')).to eq([nil, 50])
  end

  it 'keeps the persisted contact ID and empty association values while dependent deletion is pending' do
    id = thread.contact_id
    thread.contact.destroy!
    thread.inbox.destroy!
    keys = %w[contact_id contact_name contact_country inbox_name channel]
    expect(described_class.new(account: account, columns: keys).for_ids([thread.id])).to eq([keys.zip([id, nil, nil, nil, nil]).to_h])
  end

  it 'exports a recorded first response duration even when the event has no end timestamp' do
    account.reporting_events.create!(conversation: thread, name: 'first_response', value: 42)
    rows = described_class.new(account: account, columns: ['first_response_time_seconds']).for_ids([thread.id])
    expect(rows).to eq([{ 'first_response_time_seconds' => 42 }])
  end
end
