class MessageFinder
  MESSAGE_ID_MAX = 2_147_483_647

  def initialize(conversation, params)
    @conversation = conversation
    @params = params
  end

  def perform
    page = current_messages.to_a
    Message.preload_payload(page, available_records: conversation_records(page)) if page.any?
    page
  end

  private

  # Reused instead of loaded again. The dashboard header renders the same contact object, with its loaded avatar.
  # A record can be missing while its async deletion still runs.
  def conversation_records(page)
    records = [@conversation.inbox]
    records.push(@conversation.contact, @conversation.account) if page.any? { |message| sent_by_conversation_contact?(message) }
    records.compact
  end

  def sent_by_conversation_contact?(message)
    message.sender_type == 'Contact' && message.sender_id == @conversation.contact_id
  end

  def messages
    return @conversation.messages if @params[:filter_internal_messages].blank?

    @conversation.messages.where.not('private = ? OR message_type = ?', true, 2)
  end

  def current_messages
    return messages.none if oversized_message_id?(@params[:after])

    if @params[:after].present? && @params[:before].present?
      messages_between(normalized_message_id(@params[:after]), @params[:before].to_i)
    elsif @params[:before].present?
      messages_before(@params[:before].to_i)
    elsif @params[:after].present?
      messages_after(normalized_message_id(@params[:after]))
    else
      messages_latest
    end
  end

  def messages_after(after_id)
    messages.reorder('created_at asc').where('id > ?', after_id).limit(100)
  end

  def messages_before(before_id)
    return messages_latest if oversized_message_id?(before_id)

    before_id = normalized_message_id(before_id)
    latest_first_messages.where('id < ?', before_id).limit(20).reverse
  end

  def messages_between(after_id, before_id)
    message_scope = messages.reorder('created_at asc').where('id >= ?', after_id)
    message_scope = message_scope.where('id < ?', normalized_message_id(before_id)) unless oversized_message_id?(before_id)
    message_scope.limit(1000)
  end

  def messages_latest
    latest_first_messages.limit(20).reverse
  end

  # account_id lets Postgres use the (conversation_id, account_id, ...) index here.
  # On the after and between pages it would replace the primary key lookup with a read of the whole conversation.
  def latest_first_messages
    messages.where(account_id: @conversation.account_id).reorder(created_at: :desc, id: :desc)
  end

  def normalized_message_id(value)
    value.to_i.clamp(0, MESSAGE_ID_MAX)
  end

  def oversized_message_id?(value)
    value.to_i > MESSAGE_ID_MAX
  end
end
