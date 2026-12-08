module Enterprise::Api::V1::Accounts::AgentsController
  def create
    custom_role = find_custom_role
    super
    return if @agent.blank?

    associate_agent_with_custom_role(custom_role)
  end

  def update
    custom_role = find_custom_role
    super
    associate_agent_with_custom_role(custom_role)
  end

  private

  def find_custom_role
    return if params[:custom_role_id].blank? || !Current.account.feature_enabled?('custom_roles')

    Current.account.custom_roles.find(params[:custom_role_id].to_s)
  end

  def associate_agent_with_custom_role(custom_role)
    # Custom roles are a premium feature; block assigning one when the feature is disabled,
    # but still allow clearing a stale custom_role_id left over from before a downgrade.
    return if params[:custom_role_id].present? && custom_role.blank?

    @agent.current_account_user.update!(custom_role: custom_role)
  end
end
