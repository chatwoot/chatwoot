require 'rails_helper'

RSpec.describe DataExports::CleanupJob do
  let(:account) { create(:account) }
  let(:run_id) { SecureRandom.uuid }
  let(:export) do
    account.data_exports.create!(name: 'Conversations', data_type: 'conversations', export_options: { schema_version: 1 },
                                 active_run_id: run_id, status: :processing, total_records: 1, processed_records: 0)
  end
  let(:staging) { DataExports::Staging.new(export, run_id) }
  let(:batch) { DataExportBatch.create!(data_export: export, run_id: run_id, group_position: 0, page_position: 0, conversation_ids: [123]) }

  it 'sweeps interrupted and losing uploads without touching active runs' do
    winning = staging.new_prefix(batch)
    losing = staging.new_prefix(batch)
    [winning, losing].each { |prefix| staging.upload(prefix, :messages, StringIO.new("activity\n")) }
    batch.update!(storage_prefix: winning)
    described_class.perform_now(export.id, run_id)
    expect { |block| staging.download(winning, :messages, &block) }.to yield_with_args("activity\n")
    expect { described_class.enqueue_inactive_runs }.not_to have_enqueued_job(described_class)

    export.update!(active_run_id: SecureRandom.uuid)
    expect { described_class.enqueue_inactive_runs }.to have_enqueued_job(described_class).with(export.id, run_id)
    described_class.perform_now(export.id, run_id)
    expect(DataExportBatch.exists?(batch.id)).to be(false)
    [winning, losing].each do |prefix|
      expect { staging.download(prefix, :messages) }.to raise_error(ActiveStorage::FileNotFoundError)
    end
  end

  it 'reaps an upload that finished after the terminal cleanup removed its batch row' do
    prefix = staging.new_prefix(batch)
    export.update!(status: :failed, completed_at: Time.current)
    expect { described_class.perform_now(export.id, run_id) }.to have_enqueued_job(described_class).with(export.id, run_id, final_pass: true)
    staging.upload(prefix, :messages, StringIO.new('late fragment'))

    expect { described_class.perform_now(export.id, run_id, final_pass: true) }.not_to have_enqueued_job(described_class)
    expect { staging.download(prefix, :messages) }.to raise_error(ActiveStorage::FileNotFoundError)
  end

  it 'cleans up private files left by a destroyed account export' do
    prefix = staging.new_prefix(batch)
    staging.upload(prefix, :conversations, StringIO.new('1,open'))
    id = export.id
    expect { export.destroy! }.to have_enqueued_job(described_class).with(id)
    described_class.perform_now(id)
    expect { staging.download(prefix, :conversations) }.to raise_error(ActiveStorage::FileNotFoundError)
  end
end
