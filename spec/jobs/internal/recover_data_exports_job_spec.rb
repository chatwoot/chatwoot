require 'rails_helper'

RSpec.describe Internal::RecoverDataExportsJob do
  it 'releases a slot for an abandoned conversation attempt and leaves a live attempt alone' do
    account = create(:account)
    attributes = { name: 'Conversations', data_type: 'conversations', export_options: { schema_version: 1 } }
    old = account.data_exports.create!(**attributes, active_run_id: SecureRandom.uuid, updated_at: 2.days.ago)
    live = account.data_exports.create!(**attributes, active_run_id: SecureRandom.uuid)
    described_class.perform_now
    expect(old.reload).to be_failed
    expect(live.reload).to be_pending
    expect(DataExports::CleanupJob).to have_been_enqueued.with(old.id, old.active_run_id)
  end
end
