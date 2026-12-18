class Webhooks::TelegramEventsJob < MutexApplicationJob
  queue_as :default
  MESSAGE_KEYS = %w[message business_message edited_message edited_business_message].freeze

  # Telegram delivers updates of one chat in separate webhook requests, and Sidekiq processes them in parallel.
  # Conversation lookup is `find open conversation || create`, so the first two updates of a chat (for example,
  # a client message and the business owner's reply sent from the Telegram app) can create two conversations.
  # The lock is only a short race dampener: after the retries the update is processed without it instead of dropped.
  retry_on_lock_conflict wait: ->(executions) { executions.seconds }, attempts: 3, on_exhaustion: :process_without_lock

  def perform(params = {})
    return unless params[:bot_token]

    channel = Channel::Telegram.find_by(bot_token: params[:bot_token])

    if channel_is_inactive?(channel)
      log_inactive_channel(channel, params)
      return
    end

    chat_id = telegram_chat_id(params)
    return process_event_params(channel, params) if chat_id.blank?

    key = format(::Redis::Alfred::TELEGRAM_MESSAGE_MUTEX, inbox_id: channel.inbox.id, chat_id: chat_id)
    with_lock(key, 3.seconds) do
      process_event_params(channel, params)
    end
  end

  def process_without_lock(params = {})
    Rails.logger.warn("[#{self.class.name}] Processing without lock after lock retry exhaustion")
    channel = Channel::Telegram.find_by(bot_token: params[:bot_token])
    return if channel_is_inactive?(channel)

    process_event_params(channel, params)
  end

  private

  def channel_is_inactive?(channel)
    return true if channel.blank?
    return true unless channel.account.active?

    false
  end

  def log_inactive_channel(channel, params)
    message = if channel&.id
                "Account #{channel.account.id} is not active for channel #{channel.id}"
              else
                "Channel not found for bot_token: #{params[:bot_token]}"
              end
    Rails.logger.warn("Telegram event discarded: #{message}")
  end

  def telegram_chat_id(params)
    update = params[:telegram]
    return unless update.is_a?(Hash)

    update = update.with_indifferent_access

    message = update.values_at(*MESSAGE_KEYS).find { |value| value.is_a?(Hash) }
    message ||= update.dig(:callback_query, :message) if update[:callback_query].is_a?(Hash)
    chat = message[:chat] if message.is_a?(Hash)
    chat[:id] if chat.is_a?(Hash)
  end

  def process_event_params(channel, params)
    return unless params[:telegram]

    if params.dig(:telegram, :edited_message).present? || params.dig(:telegram, :edited_business_message).present?
      Telegram::UpdateMessageService.new(inbox: channel.inbox, params: params['telegram'].with_indifferent_access).perform
    else
      Telegram::IncomingMessageService.new(inbox: channel.inbox, params: params['telegram'].with_indifferent_access).perform
    end
  end
end
