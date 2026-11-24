module Enterprise::ActionCableListener
  include Events::Types
  def copilot_message_created(event)
    copilot_message = event.data[:copilot_message]
    copilot_thread = copilot_message.copilot_thread
    account = copilot_thread.account
    user = copilot_thread.user

    broadcast(account, [user.pubsub_token], COPILOT_MESSAGE_CREATED, copilot_message.push_event_data)
  end

  def copilot_message_updated(event)
    copilot_message = event.data[:copilot_message]
    copilot_thread = copilot_message.copilot_thread

    broadcast(copilot_thread.account, [copilot_thread.user.pubsub_token], COPILOT_MESSAGE_UPDATED, copilot_message.push_event_data)
  end

  private

  def inbox_user_tokens(conversation)
    tokens = super
    hidden_tokens = custom_role_hidden_tokens(conversation)
    hidden_tokens.empty? ? tokens : tokens - hidden_tokens
  end

  def custom_role_hidden_tokens(conversation)
    agents = custom_role_inbox_agents(conversation)
    return [] if agents.empty?

    participant_ids = conversation.conversation_participants.where(user_id: agents.map(&:first)).pluck(:user_id)
    agents.filter_map do |user_id, token, permissions|
      token unless conversation_permitted?(conversation, user_id, permissions, participant_ids)
    end
  end

  def custom_role_inbox_agents(conversation)
    conversation.account.account_users.agent
                .where(user_id: conversation.inbox.inbox_members.select(:user_id))
                .joins(:custom_role, :user)
                .pluck(:user_id, User.arel_table[:pubsub_token], CustomRole.arel_table[:permissions])
  end

  def conversation_permitted?(conversation, user_id, permissions, participant_ids)
    return true if permissions.include?('conversation_manage')
    return true if permissions.include?('conversation_unassigned_manage') && unassigned_or_assigned_to?(conversation, user_id)

    permissions.include?('conversation_participating_manage') && (conversation.assignee_id == user_id || participant_ids.include?(user_id))
  end

  def unassigned_or_assigned_to?(conversation, user_id)
    conversation.assignee_id == user_id || (conversation.assignee_id.nil? && conversation.assignee_agent_bot_id.nil?)
  end
end
