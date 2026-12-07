class Internal::RecoverDataExportsJob < ApplicationJob
  queue_as :housekeeping

  def perform
    DataExport.active.where(updated_at: ..5.minutes.ago).in_batches(of: 100) { |batch| recover(batch) }
    DataExports::CleanupJob.enqueue_inactive_runs
    DataExports::NotificationJob.enqueue_pending
  end

  private

  def recover(batch)
    # A worker selecting conversations holds its export row lock until all matching IDs are committed.
    available = DataExport.transaction do
      batch.lock('FOR UPDATE SKIP LOCKED').to_a.each do |export|
        next if export.updated_at > 1.day.ago

        export.update!(status: :failed, completed_at: Time.current, error_message: 'The export stopped making progress.')
      end
    end
    available.each { |export| enqueue_recovery(export) }
  end

  def enqueue_recovery(export)
    if export.failed?
      DataExports::CleanupJob.perform_later(export.id, export.active_run_id) if export.data_type == 'conversations'
    elsif export.data_type == 'conversations'
      DataExports::ConversationsJob.perform_later(export, export.active_run_id)
    elsif export.pending?
      DataExports::ContactsJob.perform_later(export, export.active_run_id)
    end
  end
end
