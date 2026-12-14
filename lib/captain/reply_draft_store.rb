class Captain::ReplyDraftStore
  EXPIRY = 1.day
  STORED_KEYS = %i[message note_for_agent no_reply_reason follow_up_context].freeze

  pattr_initialize [:conversation!, :user!]

  def waiting_customer_message
    return unless conversation.open?

    last_message = conversation.messages.where(message_type: [:incoming, :outgoing], private: false).order(:id).last
    last_message if last_message&.incoming?
  end

  def read(customer_message_id)
    stored = Redis::Alfred.get(key)
    return if stored.blank?

    draft = JSON.parse(stored).deep_symbolize_keys
    draft.slice(*STORED_KEYS) if draft[:customer_message_id] == customer_message_id
  end

  def write(customer_message_id, result)
    draft = result.slice(*STORED_KEYS).merge(customer_message_id: customer_message_id)
    Redis::Alfred.setex(key, draft.to_json, EXPIRY)
  end

  private

  def key
    format(Redis::Alfred::CAPTAIN_REPLY_DRAFT, conversation_id: conversation.id, user_id: user.id)
  end
end
