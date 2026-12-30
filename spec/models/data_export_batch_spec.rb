require 'rails_helper'

RSpec.describe DataExportBatch do
  let(:account) { create(:account) }
  let(:run_id) { SecureRandom.uuid }
  let(:export) do
    account.data_exports.create!(name: 'Test', export_options: { 'columns' => ['id'] }, status: :processing, active_run_id: run_id, total_records: 2)
  end
  let(:pages) { described_class.for_run(export, run_id) }
  let(:batch) { pages.create!(group_position: 0, page_position: 0, conversation_ids: [17, 42]) }

  it 'accepts one upload and resumes a partial transcript without advancing conversation progress' do
    cursor = { 'index' => 0, 'created_at' => Time.current.utc.iso8601(6), 'id' => 15 }
    expect(batch.commit_page!(prefix: 'winner', next_cursor: cursor, finished_count: 0)).to be true
    expect(batch.commit_page!(prefix: 'loser', next_cursor: cursor, finished_count: 0)).to be false
    continuation = pages.unfinished.sole
    expect(continuation).to have_attributes(group_ids: [17, 42], start_cursor: cursor)
    expect(export.reload.processed_records).to eq(0)
    expect(continuation.commit_page!(prefix: 'last', next_cursor: nil, finished_count: 2)).to be true
    expect(pages.ordered.pluck(:storage_prefix)).to eq(%w[winner last])
    expect(export.reload.processed_records).to eq(2)
  end

  it 'rejects an old run and removes its staging rows when the parent is deleted' do
    batch
    export.update!(active_run_id: SecureRandom.uuid)
    expect(batch.commit_page!(prefix: 'stale', next_cursor: nil, finished_count: 2)).to be false
    expect(pages.unfinished.count).to eq(1)
    expect { export.destroy! }.to change(described_class, :count).by(-1)
  end
end
