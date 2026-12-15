module Captain::Conversation::V2LifecycleEvents
  private

  def v2_generation_errored?
    @response['error'].present?
  end

  def record_v2_response_completed(message)
    Captain::ConversationEvents.response_completed(
      conversation: @conversation,
      assistant: @assistant,
      message: message,
      at: Time.current
    )
  end

  def record_v2_response_failure(reason)
    Captain::ConversationEvents.response_failed(conversation: @conversation, assistant: @assistant, reason: reason, at: Time.current)
  end

  def record_v2_failure_handoff(source:, reason_category: :tool_failure)
    Captain::ConversationEvents.handed_off(
      conversation: @conversation,
      assistant: @assistant,
      source: source,
      reason_category: reason_category,
      at: Time.current
    )
  end
end
