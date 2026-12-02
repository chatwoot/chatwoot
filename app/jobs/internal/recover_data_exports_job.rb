class Internal::RecoverDataExportsJob < ApplicationJob
  queue_as :housekeeping

  def perform
    DataExport.active.where(updated_at: ..5.minutes.ago).find_each do |export|
      if export.updated_at <= 1.day.ago
        fail_abandoned(export)
      elsif export.data_type == 'conversations'
        DataExports::ConversationsJob.perform_later(export, export.active_run_id)
      elsif export.pending?
        DataExports::ContactsJob.perform_later(export, export.active_run_id)
      end
    end
    DataExports::CleanupJob.enqueue_inactive_runs
    DataExports::NotificationJob.enqueue_pending
  end

  private

  def fail_abandoned(export)
    run_id = export.active_run_id
    export.with_lock do
      return unless export.active_run_id == run_id && (export.pending? || export.processing?) && export.updated_at <= 1.day.ago

      export.update!(status: :failed, completed_at: Time.current, error_message: 'The export stopped making progress.')
    end
    DataExports::CleanupJob.perform_later(export.id, run_id) if export.data_type == 'conversations'
  end
end
