class Captain::ReplySuggestionJob < ApplicationJob
  EVENT_NAME = 'captain.reply_suggestion.ready'.freeze

  queue_as :default
  sidekiq_options retry: false

  def perform(account:, user:, conversation_display_id:, request_id:, draft_customer_message_id: nil)
    started_at = Time.current
    log_context = "account=#{account.id} conversation=#{conversation_display_id} request=#{request_id}"
    Rails.logger.info("[CAPTAIN][ReplySuggestionJob] Started #{log_context}")

    result = generate_authorized_draft(account, user, conversation_display_id)
    store_draft(account, user, conversation_display_id, draft_customer_message_id, result)
    broadcast(account, user, conversation_display_id, request_id, result)

    Rails.logger.info("[CAPTAIN][ReplySuggestionJob] Finished #{log_context} outcome=#{outcome_for(result)} " \
                      "seconds=#{(Time.current - started_at).round(1)}")
  end

  private

  def generate_authorized_draft(account, user, conversation_display_id)
    return unauthorized_result unless authorized?(account, user, conversation_display_id)

    result = draft(account, user, conversation_display_id)
    return unauthorized_result unless authorized?(account, user, conversation_display_id)

    result
  end

  def authorized?(account, user, conversation_display_id)
    account_user = account.account_users.find_by(user_id: user.id)
    return false unless account_user

    conversation = account.conversations.find_by(display_id: conversation_display_id)
    return false unless conversation

    ConversationPolicy.new({ user: user, account: account, account_user: account_user }, conversation).show?
  end

  def unauthorized_result
    { error: I18n.t('captain.reply_suggestion.failed') }
  end

  def outcome_for(result)
    return 'error' if result[:error]
    return 'no_reply_needed' if result.key?(:no_reply_reason)

    'draft'
  end

  def draft(account, user, conversation_display_id)
    Captain::ReplySuggestionService.new(account: account, conversation_display_id: conversation_display_id, user: user).perform
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: account).capture_exception
    { error: I18n.t('captain.reply_suggestion.failed') }
  end

  def store_draft(account, user, conversation_display_id, customer_message_id, result)
    return if customer_message_id.blank?

    conversation = account.conversations.find_by!(display_id: conversation_display_id)
    store = Captain::ReplyDraftStore.new(conversation: conversation, user: user)
    return store.clear_pending(customer_message_id) if result[:error]

    store.write(customer_message_id, result)
  end

  def broadcast(account, user, conversation_display_id, request_id, result)
    return if user.pubsub_token.blank?

    payload = {
      account_id: account.id,
      conversation_id: conversation_display_id,
      request_id: request_id,
      message: result[:message],
      follow_up_context: result[:follow_up_context],
      no_reply_reason: result[:no_reply_reason],
      note_for_agent: result[:note_for_agent],
      error: result[:error]
    }.compact
    ActionCable.server.broadcast(user.pubsub_token, { event: EVENT_NAME, data: payload })
  end
end
