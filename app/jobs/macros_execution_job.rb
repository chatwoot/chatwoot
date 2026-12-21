class MacrosExecutionJob < ApplicationJob
  queue_as :medium

  def perform(macro, conversation_ids:, user:)
    account = macro.account
    scope = account.conversations.where(display_id: conversation_ids.to_a)
    # Matches BulkActionsJob#records_to_updated: a personal macro is agent-creatable
    # (MacroPolicy#execute? only checks macro authorship/global visibility), so without
    # this an agent could run arbitrary macro actions against conversations in inboxes
    # or teams they have no access to. Recomputed here (not in the controller) so a
    # membership change between enqueue and execution is honored.
    conversations = Conversations::PermissionFilterService.new(scope, user, account).perform

    return if conversations.blank?

    conversations.each do |conversation|
      ::Macros::ExecutionService.new(macro, conversation, user).perform
    end
  end
end
