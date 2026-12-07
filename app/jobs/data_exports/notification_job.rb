class DataExports::NotificationJob < ApplicationJob
  queue_as :low

  def self.enqueue_pending
    return unless ENV.fetch('SMTP_ADDRESS', nil).present? || Rails.env.development?

    DataExport.where(data_type: 'conversations', status: :completed, notification_sent_at: nil, artifacts_expired_at: nil,
                     completed_at: DataExport::FILE_RETENTION.ago..).find_each do |export|
      perform_later(export) if export.requester_authorized?
    end
  end

  def perform(data_export)
    data_export.with_lock do
      next unless data_export.completed? && data_export.notification_sent_at.nil? && data_export.requester_authorized?
      next if data_export.data_type == 'conversations' && !data_export.downloadable?

      delivered = notification(data_export).deliver_now
      data_export.update!(notification_sent_at: Time.current) if delivered?(data_export, delivered)
    end
  end

  private

  def delivered?(export, delivery)
    export.data_type == 'contacts' || (delivery.is_a?(Mail::Message) && delivery.perform_deliveries)
  end

  def notification(export)
    mailer = AdministratorNotifications::AccountNotificationMailer.with(account: export.account)
    return mailer.data_export_complete(export) unless export.data_type == 'contacts'

    url = "#{ENV.fetch('FRONTEND_URL')}/app/accounts/#{export.account_id}/settings/data/exports/#{export.id}"
    mailer.contact_export_complete(url, export.initiated_by.email)
  end
end
