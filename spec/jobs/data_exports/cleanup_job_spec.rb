require 'rails_helper'
require 'active_storage/service/mirror_service'
require 'active_storage/service/s3_service'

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

  it 'keeps cleanup and expiry retryable while S3 still lists a transcript fragment' do
    export.update!(status: :completed, completed_at: 31.days.ago)
    key = "#{staging.new_prefix(batch)}messages.jsonl"
    s3 = ActiveStorage::Service::S3Service.new(bucket: 'test-exports', region: 'us-east-1', stub_responses: true)
    mirror = ActiveStorage::Service::MirrorService.new(primary: s3, mirrors: [ActiveStorage::Blob.service])
    allow(ActiveStorage::Blob).to receive(:service).and_return(mirror)
    client = s3.bucket.client
    client.stub_responses(:list_objects_v2, contents: [{ key: key }])
    client.stub_responses(:delete_objects, errors: [{ key: key, code: 'AccessDenied' }])

    expect { described_class.perform_now(export.id, run_id) }.to raise_error(IOError, /staged export files/)
    expect(DataExportBatch.exists?(batch.id)).to be(true)
    expect { DataExports::ExpireJob.perform_now(export.id) }.to raise_error(IOError, /staged export files/)
    expect(export.reload.artifacts_expired_at).to be_nil

    client.stub_responses(:delete_objects, deleted: [{ key: key }])
    client.stub_responses(:list_objects_v2, { contents: [{ key: key }] }, { contents: [] })
    described_class.perform_now(export.id, run_id)
    DataExports::ExpireJob.perform_now(export.id)
    expect(DataExportBatch.exists?(batch.id)).to be(false)
    expect(export.reload.artifacts_expired_at).to be_present
  end
end
