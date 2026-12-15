class DataExports::UnattachedFileJob < ApplicationJob
  queue_as :housekeeping

  def perform(export_id, run_id, key)
    # Check ownership before reading attachments. Publication commits the attachment and terminal status atomically.
    if DataExport.active.exists?(id: export_id, active_run_id: run_id)
      self.class.set(wait: 1.day).perform_later(export_id, run_id, key)
      return
    end

    blob = ActiveStorage::Blob.unattached.find_by(key: key)
    return unless blob

    blob.delete
    blob.destroy!
  end
end
