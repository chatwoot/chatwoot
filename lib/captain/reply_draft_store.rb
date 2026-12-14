class Captain::ReplyDraftStore
  EXPIRY = 1.day
  PENDING_EXPIRY = 2.minutes
  STORED_KEYS = %i[message note_for_agent no_reply_reason follow_up_context].freeze
  PENDING = 'pending'.freeze
  READY = 'ready'.freeze
  HANDLED = 'handled'.freeze

  pattr_initialize [:conversation!, :user!]

  def waiting_customer_message
    return unless conversation.open?

    last_message = conversation.messages.where(message_type: [:incoming, :outgoing], private: false).order(:id).last
    last_message if last_message&.incoming?
  end

  def read(customer_message_id)
    stored = Redis::Alfred.get(key(customer_message_id))
    JSON.parse(stored).deep_symbolize_keys if stored.present?
  end

  def start(customer_message_id, request_id)
    record = { status: PENDING, request_id: request_id }
    Redis::Alfred.set(key(customer_message_id), record.to_json, nx: true, ex: PENDING_EXPIRY.to_i)
  end

  def write(customer_message_id, result)
    return if read(customer_message_id)&.dig(:status) == HANDLED

    save(customer_message_id, status: READY, draft: result.slice(*STORED_KEYS))
  end

  def mark_handled(customer_message_id)
    save(customer_message_id, status: HANDLED)
  end

  def clear_pending(customer_message_id)
    return unless read(customer_message_id)&.dig(:status) == PENDING

    Redis::Alfred.delete(key(customer_message_id))
  end

  private

  def save(customer_message_id, record)
    Redis::Alfred.set(key(customer_message_id), record.to_json, ex: EXPIRY.to_i)
  end

  def key(customer_message_id)
    format(Redis::Alfred::CAPTAIN_REPLY_DRAFT, conversation_id: conversation.id, user_id: user.id, message_id: customer_message_id)
  end
end
