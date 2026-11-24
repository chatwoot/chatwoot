module Enterprise::NotificationFinder
  private

  def all_conversations_accessible?
    super && account_user.custom_role_id.blank?
  end

  def accessible_conversations
    conversations = super
    return conversations if account_user&.custom_role_id.blank?

    permissions = account_user.custom_role&.permissions || []
    return conversations if permissions.include?('conversation_manage')

    permitted_conversations(conversations, permissions)
  end

  def permitted_conversations(conversations, permissions)
    scopes = []
    scopes << unassigned_or_mine(conversations) if permissions.include?('conversation_unassigned_manage')
    scopes << participating_or_mine(conversations) if permissions.include?('conversation_participating_manage')
    scopes.reduce(:or) || conversations.none
  end

  def unassigned_or_mine(conversations)
    conversations.where(assignee_id: nil, assignee_agent_bot_id: nil).or(conversations.where(assignee_id: current_user.id))
  end

  def participating_or_mine(conversations)
    participant_conversation_ids = ConversationParticipant.where(account_id: current_account.id, user_id: current_user.id).select(:conversation_id)
    conversations.where(assignee_id: current_user.id).or(conversations.where(id: participant_conversation_ids))
  end
end
