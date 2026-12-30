class Captain::Conversation::MessageHistoryBuilderService
  RESOLUTION_MARKER = '<conversation_boundary status="resolved" />'.freeze
  OUTGOING_SENDER_TYPES = { 'User' => 'human', 'Captain::Assistant' => 'captain', 'AgentBot' => 'bot' }.freeze

  pattr_initialize [:conversation!]

  def perform
    conversation_messages_for_context.flat_map do |message|
      message_hash = message_hash_for_context(message)
      next [] if message_hash.blank?

      message_hash[:agent_name] = message.additional_attributes['agent_name'] if message.additional_attributes&.dig('agent_name').present?
      message_hash.merge!(id: message.id, sender_type: history_sender_type(message), created_at: message.created_at)
      [message_hash, refund_prompt_answer(message)].compact
    end
  end

  private

  # A button the customer tapped on a refund prompt is their reply, and it is stored on the prompt message itself
  def refund_prompt_answer(message)
    return unless Captain::Stripe::RefundPrompt.prompt?(message)

    answer = Captain::Stripe::RefundPrompt.answer(message)
    { content: answer, role: 'user', id: message.id, sender_type: 'customer', created_at: message.created_at } if answer
  end

  def history_sender_type(message)
    return 'system' if message.activity?
    return 'customer' if message.incoming?

    outgoing_sender_type(message)
  end

  def outgoing_sender_type(message)
    content_attributes = message.content_attributes.to_h
    return 'automation' if content_attributes['automation_rule_id'].present?
    return 'campaign' if message.additional_attributes.to_h['campaign_id'].present?
    return 'human' if content_attributes['external_echo'].present?

    OUTGOING_SENDER_TYPES.fetch(message.sender_type, 'system')
  end

  def conversation_messages_for_context
    conversation.messages
                .where(private: false, message_type: [:incoming, :outgoing, :activity])
                .not_forwarded
                .reorder(created_at: :asc, id: :asc)
  end

  def message_hash_for_context(message)
    return activity_message_hash(message) if message.message_type == 'activity'

    content = prepare_multimodal_message_content(message)
    return if content.blank?

    {
      content: content,
      role: determine_role(message)
    }
  end

  def activity_message_hash(message)
    activity = message.content_attributes.to_h['activity'].to_h
    return unless activity['type'] == 'conversation_status_changed' && activity['status'] == 'resolved'

    {
      content: RESOLUTION_MARKER,
      role: 'assistant'
    }
  end

  def determine_role(message)
    message.message_type == 'incoming' ? 'user' : 'assistant'
  end

  def prepare_multimodal_message_content(message)
    if message.outgoing? && message.sender_type == 'Captain::Assistant' && !message.deleted
      message_attributes = message.additional_attributes.to_h
      response_parts_attribute = Captain::Assistant::ResponseParts::MESSAGE_ATTRIBUTE_KEY
      if message_attributes.key?(response_parts_attribute)
        return Captain::Assistant::ResponseParts.new(message_attributes[response_parts_attribute]).plain_text.presence
      end
    end

    Captain::OpenAiMessageBuilderService.new(message: message).generate_content
  end
end
