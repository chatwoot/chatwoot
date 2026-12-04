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

  it 'redispatches queued contacts and releases abandoned processing without replaying a live contact writer' do
    account = create(:account)
    attributes = { name: 'Contacts', export_options: { column_names: ['name'] }, updated_at: 10.minutes.ago }
    pending = account.data_exports.create!(**attributes, active_run_id: SecureRandom.uuid)
    live = account.data_exports.create!(**attributes, active_run_id: SecureRandom.uuid, status: :processing)
    old = account.data_exports.create!(**attributes, active_run_id: SecureRandom.uuid, status: :processing, updated_at: 2.days.ago)
    described_class.perform_now
    expect(DataExports::ContactsJob).to have_been_enqueued.with(pending, pending.active_run_id)
    expect(DataExports::ContactsJob).not_to have_been_enqueued.with(live, live.active_run_id)
    expect(old.reload).to be_failed
  end
end
