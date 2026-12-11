class DataExports::Conversations::Measurements
  def initialize(account, ids, columns)
    @account = account
    @conversations = account.conversations.where(id: ids)
    @events = account.reporting_events.where(conversation_id: ids)
    @columns = columns
  end

  def values
    result = Hash.new { |hash, id| hash[id] = {} }
    if @columns.intersect?(%w[last_resolved_at resolution_time_seconds])
      boundary_events('conversation_resolved', :desc).each do |event|
        result[event.conversation_id].merge!('last_resolved_at' => event.event_end_time, 'resolution_time_seconds' => event.value)
      end
    end
    if @columns.include?('first_response_time_seconds')
      boundary_events('first_response', :asc).each { |event| result[event.conversation_id]['first_response_time_seconds'] = event.value }
    end
    add_reply_averages(result) if @columns.include?('avg_next_response_time_seconds')
    result
  end

  private

  def add_reply_averages(result)
    @events.where(name: 'reply_time').group(:conversation_id).average(:value).each do |id, value|
      result[id]['avg_next_response_time_seconds'] = value.to_f
    end
  end

  def boundary_events(name, direction)
    table = ReportingEvent.arel_table
    events = @account.reporting_events.where(name: name).where(table[:conversation_id].eq(Conversation.arel_table[:id]))
    events = events.where.not(event_end_time: nil) if name == 'conversation_resolved'
    event_time = Arel::Nodes::NamedFunction.new('COALESCE', [table[:event_end_time], table[:created_at]])
    boundary = events.order(event_time.public_send(direction), id: direction).limit(1).select(:id)
    @events.where(id: @conversations.select(boundary.arel))
  end
end
