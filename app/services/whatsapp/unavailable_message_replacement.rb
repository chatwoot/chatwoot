# On coexistence inboxes Meta can first deliver a message as `unsupported` (error 131060), which is stored as an
# "unavailable" placeholder, and then re-deliver the same wamid with its real content. The real message replaces
# the placeholder so its content reaches the conversation and `message_created` consumers such as agent bots.
module Whatsapp::UnavailableMessageReplacement
  def already_processed_message?
    existing_message = find_message_by_source_id(messages_data.first[:id])
    return false if existing_message.blank?

    @unavailable_placeholder = existing_message if replaces_unavailable_placeholder?(existing_message)
    @unavailable_placeholder.blank?
  end

  def replaces_unavailable_placeholder?(existing_message)
    return false unless existing_message.content_attributes['is_unsupported']
    return false if message_type == 'unsupported'

    !error_webhook_event?(messages_data.first)
  end

  # Replies quote a message by its database id, so replies sent while the placeholder was shown
  # are pointed at the real message before the placeholder is removed.
  def replace_unavailable_placeholder
    later_messages = @conversation.messages.where(Message.arel_table[:id].gt(@unavailable_placeholder.id))
    later_messages.find_each do |later_message|
      next unless later_message.content_attributes[:in_reply_to] == @unavailable_placeholder.id

      later_message.update!(content_attributes: later_message.content_attributes.merge(in_reply_to: @message.id))
    end
    @unavailable_placeholder.destroy!
  end
end
