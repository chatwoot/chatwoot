require 'rails_helper'

RSpec.describe DataExports::Conversations::Selection do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:options) { { 'data_type' => 'conversations', 'filters' => filters } }
  let(:filters) { { 'created_at' => { 'gte' => 1.day.ago.utc.iso8601 } } }

  it 'pages export IDs in descending ID order and keeps the preview newest first' do
    newer = create(:conversation, account: account, created_at: 1.hour.ago)
    older = create(:conversation, account: account, created_at: 2.hours.ago)
    create(:conversation, account: account, created_at: 2.days.ago)
    selection = described_class.new(account: account, filters: filters)

    expect { |b| selection.each_id_batch(size: 1, &b) }.to yield_successive_args([older.id], [newer.id])
    expect(selection.scope.pluck(:id)).to eq([newer.id, older.id])
  end

  it 'selects a reopened conversation once for multiple qualifying resolutions on a saved export' do
    2.times do
      account.reporting_events.create!(conversation: conversation, name: 'conversation_resolved', value: 1, event_end_time: Time.current)
    end
    selection = described_class.new(account: account, filters: { 'resolved_at' => { 'gte' => 1.day.ago.utc.iso8601 } })
    expect(selection.scope.pluck(:id)).to eq([conversation.id])
  end

  it 'rejects impossible dates instead of selecting conversations on a different day' do
    filters.replace('created_at' => { 'lt' => '2026-02-30T00:00:00Z' })
    expect { DataExports::Conversations::Options.new(account: account, options: options).validate! }.to raise_error(ArgumentError)
  end

  it 'combines an inclusive lower and exclusive upper date bound with any selected account label' do
    from = Time.utc(2024, 2, 29)
    label = create(:label, account: account)
    older = create(:conversation, account: account, created_at: from)
    newer = create(:conversation, account: account, created_at: from + 1.hour)
    outside = create(:conversation, account: account, created_at: from.tomorrow)
    [older, newer, outside].each { |record| record.update!(label_list: [label.title]) }
    create(:conversation, account: account, created_at: from)
    filters.replace('created_at' => { 'gte' => from.iso8601, 'lt' => from.tomorrow.iso8601 }, 'label_ids' => [label.id])
    parsed = DataExports::Conversations::Options.new(account: account, options: options).validate!
    expect(described_class.new(account: account, filters: parsed.filters).scope.pluck(:id)).to eq([newer.id, older.id])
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
