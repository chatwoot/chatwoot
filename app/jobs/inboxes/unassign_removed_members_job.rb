class Inboxes::UnassignRemovedMembersJob < ApplicationJob
  queue_as :low

  BATCH_SIZE = 100

  def perform(inbox, user_ids, after_id = 0)
    removed_ids = user_ids - inbox.inbox_members.where(user_id: user_ids).pluck(:user_id)
    return if removed_ids.empty?

    conversations = inbox.conversations.where(account_id: inbox.account_id, assignee_id: removed_ids).where.not(status: :resolved)
    ids = conversations.where(id: (after_id + 1)..).order(:id).limit(BATCH_SIZE + 1).pluck(:id)
    batch = ids.first(BATCH_SIZE)
    batch.each { |id| unassign(inbox, conversations, id) }

    self.class.perform_later(inbox, removed_ids, batch.last) if ids.size > BATCH_SIZE
  end

  private

  def unassign(inbox, conversations, id)
    Conversation.transaction do
      conversation = conversations.lock.find_by(id: id)
      next unless conversation
      next if inbox.inbox_members.exists?(user_id: conversation.assignee_id)

      conversation.update!(assignee_id: nil)
    end
  end
end
