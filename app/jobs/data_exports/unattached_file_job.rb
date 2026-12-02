class DataExports::UnattachedFileJob < ApplicationJob
  queue_as :housekeeping

  def perform(export_id, run_id, key)
    blob = ActiveStorage::Blob.unattached.find_by(key: key)
    return unless blob

    # A large upload or delayed worker may still own this candidate.
    if DataExport.active.exists?(id: export_id, active_run_id: run_id)
      self.class.set(wait: 1.day).perform_later(export_id, run_id, key)
    else
      blob.purge
    end
  end
end
