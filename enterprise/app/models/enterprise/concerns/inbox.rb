module Enterprise::Concerns::Inbox
  extend ActiveSupport::Concern

  CREATE_LIMIT_LOCK_NAMESPACE = -1

  included do
    has_one :captain_inbox, dependent: :destroy, class_name: 'CaptainInbox'
    has_one :captain_assistant,
            through: :captain_inbox,
            class_name: 'Captain::Assistant'
    has_many :inbox_capacity_limits, dependent: :destroy
    has_many :calls, dependent: :destroy_async
    has_many :conversation_outcomes, dependent: :destroy_async
    has_one_attached :out_of_hours_call_audio
    has_one_attached :call_greeting_audio
    has_one_attached :unanswered_call_audio

    before_create :ensure_create_permitted
  end

  def rings_for_calls?
    twilio? || whatsapp?
  end

  def closed_for_calls?
    channel.respond_to?(:business_hours_calls_enabled?) && channel.business_hours_calls_enabled? && out_of_office?
  end

  def ensure_create_permitted
    self.class.connection.execute(
      self.class.sanitize_sql_array(['SELECT pg_advisory_xact_lock(?, ?)', CREATE_LIMIT_LOCK_NAMESPACE, account_id])
    )
    raise CustomExceptions::Inbox::LimitExceeded.new({}) if account.inboxes.count >= account.usage_limits[:inboxes]
  end
end
