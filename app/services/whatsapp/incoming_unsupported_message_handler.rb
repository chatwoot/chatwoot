module Whatsapp::IncomingUnsupportedMessageHandler
  private

  # WhatsApp delivers messages it cannot render (e.g. coexistence companion-device syncs that
  # fail with error 131060) as type: unsupported with no content. We still persist a placeholder
  # so the contact/conversation isn't created "headless" and agents know to check the WhatsApp app.
  def create_unsupported_message(message)
    log_error(message) if error_webhook_event?(message)
    process_in_reply_to(message)
    create_message(message, source_id: message[:id])
    @message.content = I18n.t('conversations.messages.whatsapp.unsupported_message')
    @message.content_attributes = @message.content_attributes.merge(is_unsupported: true)
    @message.save!
  end

  # On coexistence inboxes Meta can deliver the same wamid twice: first as an unsupported 131060 placeholder,
  # then with the real content (including any Click-to-WhatsApp referral). Fill the placeholder in place
  # instead of dropping the real delivery as a duplicate. Any other delivery of a stored wamid is skipped.
  def existing_message_handled?
    existing_message = find_message_by_source_id(messages_data.first[:id])
    return false if existing_message.blank?

    replace_unsupported_placeholder(existing_message) if replaceable_placeholder?(existing_message)
    true
  end

  # Source ids are looked up across all inboxes, so only fill a placeholder this inbox owns.
  def replaceable_placeholder?(existing_message)
    message_type != 'unsupported' &&
      existing_message.inbox_id == inbox.id &&
      existing_message.content_attributes['is_unsupported'].present?
  end

  # Keep the delivery status that status webhooks may already have advanced, and a referral that
  # only came with the placeholder delivery.
  def placeholder_fill_attributes(attributes)
    placeholder_referral = @unsupported_placeholder.content_attributes.slice('referral')
    content_attributes = placeholder_referral.merge(attributes[:content_attributes].deep_stringify_keys)
    attributes.except(:status).merge(content_attributes: content_attributes)
  end

  # A media delivery whose download failed brings no content. Leave the placeholder as it was
  # so a later delivery of the same wamid can still fill it.
  def unfilled_placeholder?
    @message.persisted? && @message.content.blank? && @message.attachments.empty?
  end

  def replace_unsupported_placeholder(placeholder)
    placeholder.with_lock do
      # Another worker may have filled the placeholder while this one waited for the row lock.
      if placeholder.content_attributes['is_unsupported'].present?
        @conversation = placeholder.conversation
        @contact_inbox = @conversation.contact_inbox
        @contact = @conversation.contact
        @unsupported_placeholder = placeholder
        create_messages
      end
    end
  end
end
