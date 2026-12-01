sender_data = @messages.filter_map(&:sender).uniq.index_with(&:push_event_data)

json.meta do
  json.labels @conversation.cached_label_list_array
  json.additional_attributes @conversation.additional_attributes
  json.contact sender_data[@conversation.contact] || @conversation.contact.push_event_data
  json.assignee sender_data[@conversation.assignee] || @conversation.assignee.push_event_data if @conversation.assignee.present?
  json.agent_last_seen_at @conversation.agent_last_seen_at
  json.assignee_last_seen_at @conversation.assignee_last_seen_at
end

json.payload do
  json.array! @messages do |message|
    json.partial! 'api/v1/models/message', message: message, sender_data: sender_data[message.sender]
  end
end
