class DataExports::ExpireJob < ApplicationJob
  queue_as :housekeeping
  discard_on ActiveRecord::RecordNotFound

  def perform(export_id)
    export = DataExport.find(export_id)
    blob = export.with_lock do
      return unless expirable?(export)

      exclusive_file(export)
    end

    # Keep the attachment and its key until the storage service confirms deletion. A failed delete can then be retried.
    blob&.delete
    DataExports::Staging.purge_export!(export.id) if export.data_type == 'conversations'
    export.with_lock do
      return if export.artifacts_expired_at

      export.export_file.detach
      blob&.destroy!
      export.update!(artifacts_expired_at: Time.current)
    end
  end

  private

  def expirable?(export)
    export.artifacts_expired_at.nil? && (export.completed? || export.failed?) && export.expired?
  end

  def exclusive_file(export)
    attachment = export.export_file.attachment
    return unless attachment

    blob = attachment.blob
    blob.with_lock do
      return blob unless blob.attachments.where.not(id: attachment.id).exists?

      export.export_file.detach
    end
    nil
  end
end
