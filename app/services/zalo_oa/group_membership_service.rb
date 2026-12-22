# Notes members joining or leaving a Zalo OA group chat (user_join_group, user_out_group) as an
# activity line in the group's conversation.
class ZaloOa::GroupMembershipService
  pattr_initialize [:inbox!, :params!]

  def perform
    contact_inbox = ZaloOa::GroupContactService.new(inbox: inbox, group_id: params[:group_id].to_s).perform
    conversation(contact_inbox).messages.create!(account_id: inbox.account_id, inbox_id: inbox.id, message_type: :activity, content: content)
  end

  private

  def content
    names = Array(params[:users]).map { |user| ZaloOa::GroupMembers.name_for(inbox, user[:id]) }.join(', ')
    key = params[:event_name] == 'user_join_group' ? 'joined' : 'left'
    I18n.with_locale(inbox.account.locale) { I18n.t("conversations.activity.zalo_group.#{key}", names: names) }
  end

  def conversation(contact_inbox)
    contact_inbox.conversations.where.not(status: :resolved).last ||
      Conversation.create!(account_id: inbox.account_id, inbox_id: inbox.id, contact_id: contact_inbox.contact_id, contact_inbox_id: contact_inbox.id)
  end
end
