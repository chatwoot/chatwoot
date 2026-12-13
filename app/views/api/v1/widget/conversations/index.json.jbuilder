json.merge! @conversation.widget_push_event_data if @conversation
if @sdk_app && @conversation
  last_seen = @conversation.contact_last_seen_at || Time.zone.at(0)
  unread = @conversation.messages.outgoing.where(private: false).not_deleted.where(Message.arel_table[:created_at].gt(last_seen))
  json.unread_count unread.exists? ? 1 : 0
end
