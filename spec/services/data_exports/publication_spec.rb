require 'rails_helper'

RSpec.describe DataExports::Publication do
  let(:account) { create(:account) }
  let(:requester) { create(:user, account: account, role: :administrator) }
  let(:run_id) { SecureRandom.uuid }
  let(:export) do
    account.data_exports.create!(name: 'Conversations', data_type: 'conversations', export_options: { schema_version: 1 }, initiated_by: requester,
                                 active_run_id: run_id, status: :processing, total_records: 1, processed_records: 1)
  end
  let(:publisher) { described_class.new(export, run_id) }

  def publish
    publisher.publish!(StringIO.new("1,open\n"), 'conversations-v1.csv', 'text/csv')
  end

  it 'attaches only the completed file and queues its notification once' do
    expect { expect(publish).to be(true) }.to have_enqueued_job(DataExports::NotificationJob).with(export)
    expect(DataExports::ExpireJob).to have_been_enqueued.with(export.id).at(export.reload.expires_at)
    expect(export).to be_completed
    expect(export.export_file.download).to eq("1,open\n")
    expect(export.download_expires_in).to eq(5.minutes.to_i)
    expect(publish).to be(false)
  end

  it 'caps the URL lifetime and refuses expired files before housekeeping runs' do
    publish
    travel_to(export.expires_at - 20.seconds) do
      expect(export).to be_downloadable
      expect(export.download_expires_in).to be_between(19, 21)
    end
    travel_to(export.expires_at + 1.second) do
      expect(export).not_to be_downloadable
      expect(export.download_expires_in).to eq(0)
      expect(export.export_file).to be_attached
    end
  end

  it 'rejects a revoked requester and cleans up a candidate whose run changes during the upload' do
    membership = account.account_users.find_by!(user: requester)
    membership.update!(role: :agent)
    expect { publish }.to raise_error(Pundit::NotAuthorizedError)
    membership.update!(role: :administrator)
    allow(ActiveStorage::Blob).to receive(:create_and_upload!).and_wrap_original do |original, **kwargs|
      original.call(**kwargs).tap { export.update!(active_run_id: SecureRandom.uuid) }
    end
    expect { expect(publish).to be(false) }.to have_enqueued_job(DataExports::UnattachedFileJob).at(:no_wait)
    expect(export.reload).to be_processing
    expect(export.export_file).not_to be_attached
  end

  it 'retries an interrupted orphan deletion with its original storage key' do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new('orphan'), filename: 'orphan.csv', content_type: 'text/csv')
    export.update!(status: :failed, completed_at: Time.current)
    allow(blob.service).to receive(:delete).with(blob.key).and_raise(IOError)
    expect { DataExports::UnattachedFileJob.perform_now(export.id, run_id, blob.key) }.to raise_error(IOError)
    expect(ActiveStorage::Blob.exists?(key: blob.key)).to be(true)
    allow(blob.service).to receive(:delete).and_call_original
    DataExports::UnattachedFileJob.perform_now(export.id, run_id, blob.key)
    expect(blob.service.exist?(blob.key)).to be(false)
  end

  it 'purges an orphaned candidate after the attempt loses ownership' do
    orphan = ActiveStorage::Blob.create_and_upload!(io: StringIO.new('orphan'), filename: 'orphan.csv', content_type: 'text/csv')
    service = orphan.service
    DataExports::UnattachedFileJob.perform_now(export.id, run_id, orphan.key)
    expect(service.exist?(orphan.key)).to be(true)
    export.update!(status: :failed, completed_at: Time.current)
    DataExports::UnattachedFileJob.perform_now(export.id, run_id, orphan.key)
    expect(service.exist?(orphan.key)).to be(false)
    travel 31.days do
      expect(export).not_to be_retryable
    end
  end
end
