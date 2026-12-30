class CaptainListener < BaseListener
  include ::Events::Types

  def message_updated(event)
    message = event.data[:message]
    return answer_refund_prompt(message) if Captain::Stripe::RefundPrompt.prompt?(message)
    return check_verification_code(message, event.data[:previous_changes]) if Captain::EmailVerification::Prompt.prompt?(message)
    return unless message.input_csat?

    response = CsatSurveyResponse.find_by(message: message)
    return unless response

    tracker(message.conversation).record_csat(response: response)
  end

  def conversation_resolved(event)
    conversation = extract_conversation_and_account(event)[0]
    tracker(conversation).record_resolution(at: event.timestamp)

    assistant = conversation.inbox.captain_assistant

    return unless conversation.inbox.captain_active?

    Captain::Llm::ContactNotesService.new(assistant, conversation).generate_and_update_notes if assistant.config['feature_memory'].present?
    Captain::Llm::ConversationFaqJob.perform_later(conversation, assistant) if assistant.config['feature_faq'].present?
  end

  private

  def answer_refund_prompt(message)
    return if message.submitted_values.blank? || message.additional_attributes[Captain::Stripe::RefundPrompt::ANSWERED]

    Captain::Stripe::RefundPromptJob.perform_later(message)
  end

  def check_verification_code(message, previous_changes)
    return unless previous_changes.key?('content_attributes') && message.submitted_values.present?

    Captain::EmailVerification::PromptJob.perform_later(message)
  end

  def tracker(conversation)
    Captain::ConversationOutcomeTracker.new(conversation: conversation)
  end
end
