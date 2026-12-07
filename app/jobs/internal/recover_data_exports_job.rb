class Internal::RecoverDataExportsJob < ApplicationJob
  queue_as :housekeeping

  def perform
    DataExport.active.where(data_type: 'conversations', updated_at: ..5.minutes.ago).in_batches(of: 100) { |batch| recover(batch) }
    DataExports::CleanupJob.enqueue_inactive_runs
    DataExports::NotificationJob.enqueue_pending
  end

  private

  def recover(batch)
    # A worker selecting conversations holds its export row lock until all matching IDs are committed.
    available = DataExport.transaction do
      batch.lock('FOR UPDATE SKIP LOCKED').to_a.each do |export|
        next if export.updated_at > 1.day.ago

        export.update!(status: :failed, completed_at: Time.current, error_message: 'The conversation export stopped making progress.')
      end
    end
    available.each { |export| enqueue_recovery(export) }
  end

  def enqueue_recovery(export)
    if export.failed?
      DataExports::CleanupJob.perform_later(export.id, export.active_run_id)
    else
      DataExports::ConversationsJob.perform_later(export, export.active_run_id)
    end
  end
end
