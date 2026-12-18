module Whatsapp::IncomingReactionMessageHandler
  # Incoming WhatsApp reactions are stored as an incoming message that replies to the reacted message,
  # so agents see them in the timeline and webhooks/agent bots receive message_created (#10411).
  # Reactions echoed from the business's own WhatsApp app are not the customer's, so they are ignored.
  def process_reaction
    return if outgoing_echo

    target = reacted_message
    return if target.blank?
    return if find_message_by_source_id(messages_data.first[:id])
    return unless lock_message_source_id!

    set_contact
    return if @contact.blank? || @contact.blocked?

    create_reaction_message(target)
  end

  # nil when the customer removed the reaction (empty emoji) or reacted to a message this inbox does not have
  def reacted_message
    reaction = messages_data.first[:reaction] || {}
    return if reaction[:emoji].blank?

    inbox.messages.find_by(source_id: reaction[:message_id])
  end

  def create_reaction_message(target)
    target.conversation.messages.create!(
      account_id: inbox.account_id,
      inbox_id: inbox.id,
      message_type: :incoming,
      sender: @contact,
      source_id: messages_data.first[:id],
      content: messages_data.first[:reaction][:emoji],
      content_attributes: { in_reply_to: target.id, in_reply_to_external_id: target.source_id, is_reaction: true }
    )
  end
end
