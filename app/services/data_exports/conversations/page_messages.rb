class DataExports::Conversations::PageMessages
  FETCH_SIZE = 32
  ASSOCIATIONS = [:sender, { attachments: { file_attachment: :blob } }].freeze

  def initialize(account, ids, cursor)
    @scope = account.messages.where(conversation_id: ids).reorder(nil)
    # A small group needs one preload across its conversations. For a large transcript keep the seek and ordering inside its own index.
    return if cursor.key?('id')

    sample = @scope.limit(FETCH_SIZE + 1).pluck(:id)
    return unless sample.size <= FETCH_SIZE

    @by_conversation = @scope.where(id: sample).order(:created_at, :id).preload(*ASSOCIATIONS).group_by(&:conversation_id)
  end

  def each(conversation_id, cursor, &)
    return @by_conversation.fetch(conversation_id, []).each(&) if @by_conversation

    messages = @scope.where(conversation_id: conversation_id).preload(*ASSOCIATIONS)
    after = [Time.iso8601(cursor.fetch('created_at')), cursor.fetch('id')] if cursor.key?('id')
    DataExports::Conversations::RecordCursor.each_page(messages, size: FETCH_SIZE, order: :asc, after: after) do |batch|
      batch.each(&)
    end
  end
end
