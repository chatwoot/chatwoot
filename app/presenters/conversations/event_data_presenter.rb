class Conversations::EventDataPresenter < SimpleDelegator
  def push_data
    {
      additional_attributes: additional_attributes,
      **push_reply_state,
      channel: inbox.try(:channel_type),
      contact_inbox: push_contact_inbox,
      id: display_id,
      inbox_id: inbox_id,
      messages: push_messages,
      labels: label_list,
      meta: push_meta,
      status: status,
      custom_attributes: custom_attributes,
      snoozed_until: snoozed_until,
      unread_count: message_summary.unread_count,
      first_reply_created_at: first_reply_created_at,
      priority: priority,
      waiting_since: waiting_since.to_i,
      **push_timestamps
    }
  end

  # Like #push_data but with message text normalized for external integrations (webhooks).
  def webhook_data
    push_data.merge(
      account: account.webhook_data,
      messages: webhook_push_messages
    )
  end

  # The widget learns the conversation's id, inbox, read state and status, not the contact or the agents
  def widget_data
    {
      id: display_id,
      inbox_id: inbox_id,
      contact_last_seen_at: contact_last_seen_at.to_i,
      status: status
    }
  end

  private

  def push_messages
    [messages.where(account_id: account_id).chat.last&.push_event_data].compact
  end

  def webhook_push_messages
    [messages.where(account_id: account_id).where.not(message_type: :activity).last&.webhook_push_event_data].compact
  end

  def push_reply_state
    {
      anonymous_caller: contact_inbox&.anonymous_caller?,
      can_reply: can_reply?
    }
  end

  # Sends the values of the session and not the record. A queued job loads a record again when it runs,
  # so its hmac_verified could differ from the one in meta. The proven identifier stays out of the payload.
  def push_contact_inbox
    contact_inbox&.as_json(except: :verified_identifier)&.merge('hmac_verified' => session_verified?)
  end

  def session_verified?
    contact_inbox&.verified?(contact)
  end

  def push_meta
    {
      sender: contact.push_event_data,
      assignee: assigned_entity&.push_event_data,
      assignee_type: assignee_type,
      team: team&.push_event_data,
      hmac_verified: session_verified?,
      participant_ids: conversation_participants.pluck(:user_id)
    }
  end

  def push_timestamps
    {
      agent_last_seen_at: agent_last_seen_at.to_i,
      contact_last_seen_at: contact_last_seen_at.to_i,
      last_activity_at: last_activity_at.to_i,
      last_message_at: last_message_at&.to_f,
      timestamp: last_activity_at.to_i,
      created_at: created_at.to_i,
      updated_at: updated_at.to_f
    }
  end
end
Conversations::EventDataPresenter.prepend_mod_with('Conversations::EventDataPresenter')
