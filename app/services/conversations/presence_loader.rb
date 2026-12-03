# Reads the presence a conversation list shows, for the whole page in one Redis round trip.
# The list shows the presence of each contact, and the availability of each assignee and of each
# agent who sent a summary message. Run it after Conversations::MessageSummaryLoader, which loads
# those messages.
class Conversations::PresenceLoader
  def initialize(conversations)
    @conversations = conversations
  end

  # Returns the given conversations, so a controller can wrap the query that loads its page
  def perform
    @conversations.group_by(&:account_id).each do |account_id, conversations|
      load_account(account_id, conversations)
    end
    @conversations
  end

  private

  def load_account(account_id, conversations)
    contacts = conversations.filter_map(&:contact)
    account_users = auto_offline_account_users(conversations)
    return if contacts.empty? && account_users.empty?

    presences = OnlineStatusTracker.load_presences(account_id, contact_ids: contacts.map(&:id).uniq, user_ids: account_users.map(&:user_id).uniq)
    assign(contacts, presences[:contacts], &:id)
    assign(account_users, presences[:users], &:user_id)
  end

  # Several records can stand for one contact or user, for example an assignee who also sent a message
  def assign(records, presences)
    records.each { |record| record.loaded_presence = presences.fetch(yield(record)) }
  end

  # An agent's presence decides their availability only when they go offline automatically
  def auto_offline_account_users(conversations)
    shown_users(conversations).filter_map(&:current_account_user).select(&:auto_offline)
  end

  def shown_users(conversations)
    senders = conversations.flat_map do |conversation|
      summary = conversation.message_summary
      [summary.last_message, summary.last_non_activity_message].compact.map(&:sender)
    end
    (conversations.map(&:assignee) + senders).grep(User)
  end
end
