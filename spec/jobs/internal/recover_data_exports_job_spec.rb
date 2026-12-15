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

  context 'when another worker holds an export row lock' do
    self.use_transactional_tests = false

    let(:account) { create(:account) }
    let(:worker_connection) { DataExport.connection_pool.checkout }
    let(:attributes) { { name: 'Conversations', data_type: 'conversations', export_options: { schema_version: 1 } } }

    after do
      DataExport.connection_pool.checkin(worker_connection)
      perform_enqueued_jobs(only: ActiveRecord::DestroyAssociationAsyncJob) { account.destroy! }
    end

    it 'skips locked rows during both redispatch and abandonment, then recovers them once unlocked' do
      stale = account.data_exports.create!(**attributes, active_run_id: SecureRandom.uuid, updated_at: 10.minutes.ago)
      abandoned = account.data_exports.create!(**attributes, active_run_id: SecureRandom.uuid, updated_at: 2.days.ago)
      worker_connection.transaction do
        locks = account.data_exports.where(id: [stale.id, abandoned.id]).select(:id).lock
        expect(worker_connection.select_values(locks.arel)).to contain_exactly(stale.id, abandoned.id)
        described_class.perform_now
        expect(DataExports::ConversationsJob).not_to have_been_enqueued.with(stale, stale.active_run_id)
        expect(abandoned.reload).to be_pending
      end

      described_class.perform_now
      expect(DataExports::ConversationsJob).to have_been_enqueued.with(stale, stale.active_run_id)
      expect(abandoned.reload).to be_failed
      expect(DataExports::CleanupJob).to have_been_enqueued.with(abandoned.id, abandoned.active_run_id)
    end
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
