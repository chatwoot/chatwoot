# What a conversation payload shows from the conversation's messages.
class Conversations::MessageSummary
  def initialize(conversation)
    @conversation = conversation
  end

  # The dashboard seeds the message thread from this message and then paginates BACKWARD
  # by id (before: messages[0].id), so the seed has to be the latest message. An auto-resolve
  # can create the input_csat survey and activity messages in the same second. With an activity
  # as the seed, the thread would never load a survey with a higher id.
  def last_message
    messages.includes([{ attachments: [{ file_attachment: [:blob] }] }]).latest_first.first
  end

  def last_non_activity_message
    messages.non_activity_messages.first
  end

  def unread_count
    @conversation.unread_incoming_messages.count
  end

  private

  def messages
    @conversation.messages.where(account_id: @conversation.account_id)
  end
end
