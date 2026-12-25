class Inboxes::RemoveMembers
  def initialize(inbox, removed_members)
    @inbox = inbox
    @removed_members = removed_members
  end

  def perform
    return if @removed_members.empty?

    user_ids = @removed_members.map(&:user_id)
    ActiveRecord.after_all_transactions_commit do
      Inboxes::UnassignRemovedMembersJob.perform_later(@inbox, user_ids)
      @inbox.update_account_cache
    end
  end
end
