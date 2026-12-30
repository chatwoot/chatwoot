# Loads the message summary of every given conversation in two queries, so that a page
# of conversations does not query its messages one conversation at a time. A third query
# runs when an inbox on the page limits how long agents can reply.
class Conversations::MessageSummaryLoader
  # Answers the same questions as Conversations::MessageSummary, from values that are already loaded.
  # Incoming messages are loaded only after the start of the conversation's reply window, and nil
  # means the conversation's inbox has no window.
  LoadedSummary = Data.define(:last_message, :last_non_activity_message, :unread_count,
                              :incoming_loaded_after, :last_incoming_message_at) do
    def incoming_message_since?(time)
      if incoming_loaded_after.nil? || time < incoming_loaded_after
        raise ArgumentError, "incoming messages before #{incoming_loaded_after.inspect} were not loaded, asked for #{time}"
      end

      last_incoming_message_at.present? && last_incoming_message_at > time
    end
  end

  def initialize(conversations)
    @conversations = conversations
    @conversations_by_id = conversations.index_by(&:id)
  end

  # Returns the given conversations, so a controller can wrap the query that loads its page
  def perform
    return @conversations if @conversations_by_id.empty?

    rows = Conversations::MessageSummaryQuery.new(@conversations_by_id.keys).rows
    messages = load_messages(rows.flat_map { |row| [row.last_message_id, row.last_non_activity_message_id] })
    window_starts = reply_window_starts
    incoming_times = last_incoming_message_times(window_starts)

    rows.each do |row|
      @conversations_by_id[row.conversation_id].message_summary = LoadedSummary.new(
        last_message: messages[row.last_message_id],
        last_non_activity_message: messages[row.last_non_activity_message_id],
        unread_count: row.unread_count,
        incoming_loaded_after: window_starts[row.conversation_id],
        last_incoming_message_at: incoming_times[row.conversation_id]
      )
    end
    @conversations
  end

  private

  # Where the reply window of each conversation starts, for conversations whose inbox has one.
  # The window depends only on the inbox, so each inbox reads its settings once.
  def reply_window_starts
    now = Time.current
    @conversations.group_by(&:inbox_id).each_with_object({}) do |(_inbox_id, conversations), starts|
      window = Conversations::MessageWindowService.new(conversations.first).messaging_window
      conversations.each { |conversation| starts[conversation.id] = now - window } if window
    end
  end

  # Reads only the incoming messages inside the longest window, so a long history adds nothing.
  # Correlated per conversation, Postgres picks the index without the message type and would walk
  # the history of a conversation the contact has not written to in a while.
  def last_incoming_message_times(window_starts)
    return {} if window_starts.empty?

    Message.unscoped
           .where(conversation_id: window_starts.keys, account_id: @conversations.map(&:account_id).uniq, message_type: :incoming)
           .where(Message.arel_table[:created_at].gt(window_starts.values.min))
           .group(:conversation_id)
           .maximum(:created_at)
  end

  def load_messages(message_ids)
    messages = Message.where(id: message_ids.compact.uniq).index_by(&:id)
    Message.preload_payload(messages.values)
    # The message payload reads the unread count from its conversation, which has to be the one holding the loaded summary
    messages.each_value { |message| message.association(:conversation).target = @conversations_by_id[message.conversation_id] }
    messages
  end
end
