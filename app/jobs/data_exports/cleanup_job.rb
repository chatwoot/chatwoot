class DataExports::CleanupJob < ApplicationJob
  queue_as :housekeeping

  def self.enqueue_inactive_runs
    exports = DataExport.arel_table
    batches = DataExportBatch.arel_table
    inactive = exports[:active_run_id].is_distinct_from(batches[:run_id]).or(exports[:status].in(DataExport.statuses.values_at(:completed, :failed)))
    DataExportBatch.joins(:data_export).where(group_position: 0, page_position: 0).where(inactive).find_each do |batch|
      perform_later(batch.data_export_id, batch.run_id)
    end
  end

  def perform(export_id, run_id = nil, final_pass: false)
    export = DataExport.find_by(id: export_id)
    return if export && (run_id.nil? || DataExport.active.exists?(id: export_id, active_run_id: run_id))

    # A superseded worker can have a bounded upload in flight when we delete its prefix.
    self.class.set(wait: 1.day).perform_later(export_id, run_id, final_pass: true) unless final_pass
    return DataExports::Staging.purge_export!(export_id) unless export

    DataExports::Staging.new(export, run_id).purge_run!
    DataExportBatch.where(data_export_id: export_id, run_id: run_id).in_batches.delete_all
  end
end
