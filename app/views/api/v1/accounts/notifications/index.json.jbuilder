json.data do
  json.meta do
    json.unread_count @unread_count
    json.count @count
    json.current_page @current_page
  end

  json.payload do
    json.array! @notifications do |notification|
      available = notification.primary_actor_type != 'Conversation' || @accessible_conversation_ids.include?(notification.primary_actor_id)
      json.id notification.id
      json.notification_type notification.notification_type
      json.available available
      json.primary_actor_type notification.primary_actor_type
      json.primary_actor_id notification.primary_actor_id
      json.read_at notification.read_at
      json.created_at notification.created_at.to_i
      json.last_activity_at notification.last_activity_at.to_i
      json.snoozed_until notification.snoozed_until
      next unless available

      json.push_message_title notification.push_message_title
      json.push_message_body notification.push_message_body
      # TODO: front end assumes primary actor to be conversation. should fix in future
      json.primary_actor notification.primary_actor.push_event_data
      # Secondary actor could be nil for cases like system assigning conversation
      json.secondary_actor notification.secondary_actor&.push_event_data
      json.user notification.user.push_event_data
      json.meta notification.meta
    end
  end
end
