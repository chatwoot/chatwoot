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

  def assignee_changed(event)
    super
    tokens = custom_role_revoked_tokens(event)
    return if tokens.empty?

    conversation, account = extract_conversation_and_account(event)
    broadcast(account, tokens, ASSIGNEE_CHANGED, conversation.push_event_data.merge(automatic_assignment: automatic_assignment?(event)))
  end

  def message_created(event)
    super
    message = event.data[:message]
    tokens = mentioned_agent_tokens(message)
    return if tokens.empty?

    broadcast(message.account, tokens, MESSAGE_CREATED, message.push_event_data)
  end

  private

  def mentioned_agent_tokens(message)
    return [] unless message.private? && message.content.to_s.include?('mention://')

    user_ids = mentioned_user_ids(message)
    return [] if user_ids.empty?

    conversation = message.conversation
    assignment = current_assignment(conversation)
    custom_role_agents(conversation).filter_map do |agent|
      agent[:token] if user_ids.include?(agent[:user_id]) && joins_through_mention?(agent, assignment)
    end
  end

  def joins_through_mention?(agent, assignment)
    !agent_permitted?(agent, assignment) && agent_permitted?(agent.merge(participant: true), assignment)
  end

  def mentioned_user_ids(message)
    user_ids = message.content.scan(%r{\(mention://user/(\d+)/(.+?)\)}).map(&:first)
    team_ids = message.content.scan(%r{\(mention://team/(\d+)/(.+?)\)}).map(&:first)
    user_ids += message.account.teams.joins(:team_members).where(id: team_ids).pluck('team_members.user_id') if team_ids.present?
    user_ids.map(&:to_i).uniq
  end

  def inbox_user_tokens(conversation)
    tokens = super
    assignment = current_assignment(conversation)
    hidden_tokens = custom_role_agents(conversation).filter_map { |agent| agent[:token] unless agent_permitted?(agent, assignment) }
    hidden_tokens.empty? ? tokens : tokens - hidden_tokens
  end

  def custom_role_revoked_tokens(event)
    conversation = event.data[:conversation]
    previous = previous_assignment(conversation, event.data[:changed_attributes])
    return [] if previous.blank?

    current = current_assignment(conversation)
    custom_role_agents(conversation).filter_map do |agent|
      agent[:token] if agent_permitted?(agent, previous) && !agent_permitted?(agent, current)
    end
  end

  def current_assignment(conversation)
    { assignee_id: conversation.assignee_id, assignee_agent_bot_id: conversation.assignee_agent_bot_id }
  end

  def previous_assignment(conversation, changes)
    return unless changes.is_a?(Hash)

    changes = changes.stringify_keys
    return unless changes.key?('assignee_id') || changes.key?('assignee_agent_bot_id')

    current_assignment(conversation).to_h { |key, value| [key, changes.key?(key.to_s) ? changes[key.to_s].first : value] }
  end

  def custom_role_agents(conversation)
    rows = conversation.account.account_users.agent
                       .where(user_id: conversation.inbox.inbox_members.select(:user_id))
                       .joins(:custom_role, :user)
                       .pluck(:user_id, User.arel_table[:pubsub_token], CustomRole.arel_table[:permissions])
    return [] if rows.empty?

    participant_ids = conversation.conversation_participants.where(user_id: rows.map(&:first)).pluck(:user_id)
    rows.map do |user_id, token, permissions|
      { user_id: user_id, token: token, permissions: permissions, participant: participant_ids.include?(user_id) }
    end
  end

  def agent_permitted?(agent, assignment)
    permissions = agent[:permissions]
    assigned = assignment[:assignee_id] == agent[:user_id]
    return true if permissions.include?('conversation_manage')
    return true if permissions.include?('conversation_unassigned_manage') && (assigned || unassigned?(assignment))

    permissions.include?('conversation_participating_manage') && (assigned || agent[:participant])
  end

  def unassigned?(assignment)
    assignment[:assignee_id].nil? && assignment[:assignee_agent_bot_id].nil?
  end
end
