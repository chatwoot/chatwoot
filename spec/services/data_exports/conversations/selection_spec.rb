require 'rails_helper'

RSpec.describe DataExports::Conversations::Selection do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:options) { { 'data_type' => 'conversations', 'filters' => filters } }
  let(:filters) { { 'resolved_at' => { 'gte' => 1.day.ago.utc.iso8601 } } }

  it 'selects a reopened conversation once for multiple qualifying resolutions' do
    2.times do
      account.reporting_events.create!(conversation: conversation, name: 'conversation_resolved', value: 1, event_end_time: Time.current)
    end
    selection = described_class.new(account: account, filters: filters)
    expect(selection.scope.pluck(:id)).to eq([conversation.id])
  end

  it 'pins the file options and preserves the explicit filter bounds' do
    config = DataExports::Conversations::Options.new(account: account, options: options).validate!
    expect(config.stored_options).to include('schema_version' => 1, 'filters' => filters, 'include_message_history' => false)
    expect(config.columns.first).to eq('conversation_display_id')
  end

  it 'rejects unsupported columns and foreign inboxes' do
    invalid = options.merge('columns' => %w[conversation_display_id resolved_by])
    expect { DataExports::Conversations::Options.new(account: account, options: invalid).validate! }.to raise_error(ArgumentError)
    filters.replace('inbox_ids' => [create(:inbox).id])
    expect { DataExports::Conversations::Options.new(account: account, options: options).validate! }.to raise_error(ArgumentError)
  end
end
