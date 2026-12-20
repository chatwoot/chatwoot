class Api::V1::Accounts::AssignableAgentsController < Api::V1::Accounts::BaseController
  before_action :fetch_inboxes

  def index
    # TODO: Remove this opt-in once mobile clients support AI assignees in this payload.
    @include_ai_assignees = params[:include_ai_assignees].present?
    agent_ids = @inboxes.map do |inbox|
      authorize inbox, :show?
      inbox.members.pluck(:user_id)
    end
    agents = Current.account.users.where(id: agent_ids.reduce(:&))
    @assignable_agents = agents.or(Current.account.administrators).preload(:account_users, avatar_attachment: :blob)
    @agent_bots = @include_ai_assignees ? AgentBot.accessible_to(Current.account) : []
  end

  private

  def fetch_inboxes
    @inboxes = Current.account.inboxes.find(permitted_params[:inbox_ids])
  end

  def permitted_params
    params.permit(inbox_ids: [])
  end
end

Api::V1::Accounts::AssignableAgentsController.prepend_mod_with('Api::V1::Accounts::AssignableAgentsController')
