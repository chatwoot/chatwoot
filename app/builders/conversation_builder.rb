class ConversationBuilder
  pattr_initialize [:params!, :contact_inbox!]

  def perform
    look_up_exising_conversation || create_new_conversation
  end

  private

  def look_up_exising_conversation
    return unless @contact_inbox.inbox.lock_to_single_conversation?

    @contact_inbox.conversations.last
  end

  def create_new_conversation
    ::Conversation.create!(conversation_params)
  end

  def conversation_params
    additional_attributes = params[:additional_attributes]&.permit! || {}
    custom_attributes = params[:custom_attributes]&.permit! || {}
    status = params[:status].present? ? { status: params[:status] } : {}

    # TODO: temporary fallback for the old bot status in conversation, we will remove after couple of releases
    # commenting this out to see if there are any errors, if not we can remove this in subsequent releases
    # status = { status: 'pending' } if status[:status] == 'bot'
    {
      account_id: @contact_inbox.inbox.account_id,
      inbox_id: @contact_inbox.inbox_id,
      contact_id: @contact_inbox.contact_id,
      contact_inbox_id: @contact_inbox.id,
      additional_attributes: additional_attributes,
      custom_attributes: custom_attributes,
      snoozed_until: params[:snoozed_until],
      assignee_id: valid_assignee_id,
      team_id: valid_team_id
    }.merge(status)
  end

  def account
    @account ||= @contact_inbox.inbox.account
  end

  # A caller-supplied assignee_id/team_id must belong to this conversation's own
  # account; otherwise the conversation (and its API response) ends up pointing at
  # another tenant's user/team, including that team's supervisor identity.
  def valid_assignee_id
    return if params[:assignee_id].blank?

    account.users.where(id: params[:assignee_id]).pick(:id)
  end

  def valid_team_id
    return if params[:team_id].blank?

    account.teams.where(id: params[:team_id]).pick(:id)
  end
end
