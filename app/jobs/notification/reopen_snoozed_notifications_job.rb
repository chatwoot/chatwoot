class Notification::ReopenSnoozedNotificationsJob < ApplicationJob
  queue_as :low

  def perform
    Notification.where(snoozed_until: 3.days.ago..Time.current).find_in_batches(batch_size: 100) do |notifications_batch|
      notifications_batch.each do |notification|
        update_notification(notification)
      end
    end
  end

  private

  def update_notification(notification)
    attributes = {
      snoozed_until: nil,
      updated_at: Time.current,
      last_activity_at: Time.current,
      meta: (notification.meta || {}).merge('last_snoozed_at' => notification.snoozed_until),
      read_at: nil
    }
    return notification.update!(attributes) if reopenable?(notification)

    notification.update_columns(attributes) # rubocop:disable Rails/SkipsModelValidations
  end

  def reopenable?(notification)
    return true unless notification.primary_actor_type == 'Conversation'

    NotificationFinder.new(notification.user, notification.account).conversation_accessible?(notification.primary_actor_id)
  end
end
