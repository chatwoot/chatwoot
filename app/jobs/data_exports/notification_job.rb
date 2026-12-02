class DataExports::NotificationJob < ApplicationJob
  queue_as :low

  def self.enqueue_pending
    DataExport.where(data_type: 'conversations', status: :completed, notification_sent_at: nil, artifacts_expired_at: nil,
                     completed_at: DataExport::FILE_RETENTION.ago..).find_each do |export|
      perform_later(export) if export.requester_authorized?
    end
  end

  def perform(data_export)
    data_export.with_lock do
      next unless data_export.downloadable? && data_export.notification_sent_at.nil? && data_export.requester_authorized?

      mailer = AdministratorNotifications::AccountNotificationMailer.with(account: data_export.account)
      mailer.data_export_complete(data_export).deliver_now
      data_export.update!(notification_sent_at: Time.current)
    end
  end
end
