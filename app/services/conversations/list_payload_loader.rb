# Loads what a conversation list shows, for the whole page, so that rendering does not
# query the database or Redis once per conversation.
class Conversations::ListPayloadLoader
  def initialize(conversations)
    @conversations = conversations
  end

  # Returns the given conversations, so a controller can wrap the query that loads its page
  def perform
    Conversations::MessageSummaryLoader.new(@conversations).perform
    # Presence covers the agents who sent the summary messages, so it runs after them
    Conversations::PresenceLoader.new(@conversations).perform
    @conversations
  end
end
