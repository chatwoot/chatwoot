require 'rails_helper'

RSpec.describe DataExports::ExpireJob do
  let(:account) { create(:account) }
  let(:export) do
    account.data_exports.create!(name: 'Conversations', data_type: 'conversations', status: :completed, completed_at: 29.days.ago,
                                 export_options: { schema_version: 1 }, export_file: { io: StringIO.new('rows'), filename: 'conversations.csv' })
  end

  it 'preserves an unexpired file and removes its private object at the retention boundary' do
    blob = export.export_file.blob
    described_class.perform_now(export.id)
    expect(blob.service.exist?(blob.key)).to be(true)
    travel_to(export.expires_at, with_usec: true) { described_class.perform_now(export.id) }
    expect(blob.service.exist?(blob.key)).to be(false)
    expect(export.reload.artifacts_expired_at).to be_present
  end

  it 'keeps the private object discoverable when deletion fails and retries its removal' do
    export.update!(completed_at: 31.days.ago)
    blob = export.export_file.blob
    allow(blob.service).to receive(:delete).with(blob.key).and_raise(IOError, 'Storage unavailable')
    expect { described_class.perform_now(export.id) }.to raise_error(IOError)

    expect(export.reload.artifacts_expired_at).to be_nil
    expect(export.export_file).to be_attached
    expect(export).not_to be_downloadable
    allow(blob.service).to receive(:delete).and_call_original

    described_class.perform_now(export.id)
    expect(blob.service.exist?(blob.key)).to be(false)
    expect(export.reload.artifacts_expired_at).to be_present
  end

  it 'preserves another attachment sharing an expired entry’s blob until the last entry expires' do
    blob = export.export_file.blob
    other = account.data_exports.create!(name: 'Shared file', status: :completed, completed_at: Time.current,
                                         export_options: { column_names: ['email'] }, export_file: blob)
    travel_to(export.expires_at, with_usec: true) { described_class.perform_now(export.id) }
    expect(export.reload.export_file).not_to be_attached
    expect(other.reload.export_file.download).to eq('rows')
    travel_to(other.expires_at, with_usec: true) { described_class.perform_now(other.id) }
    expect(blob.service.exist?(blob.key)).to be(false)
  end
end
