class Inboxes::RemoveMembers
  def initialize(inbox, removed_members)
    @inbox = inbox
    @removed_members = removed_members
  end

  def perform
    return if @removed_members.empty?

    unassign_active_conversations
    @inbox.update_account_cache
  end

  private

  def unassign_active_conversations
    @inbox.conversations
          .where(assignee_id: @removed_members.map(&:user_id))
          .where.not(status: :resolved)
          .find_each { |conversation| conversation.update!(assignee_id: nil) }
  end
end
