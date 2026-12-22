# Joins a Zalo user to the ZBS messages that were sent to their phone number before we knew their
# Zalo user id, so their replies land with those messages. Zalo documents no link between a phone
# send and the OA user id; the only documented source is the phone the user shares with the OA
# (shared_info on the user detail API, or the user_submit_info event).
class ZaloOa::Zbs::ReplyLinker
  pattr_initialize [:inbox!, :user_id!, :phone!]

  def perform
    normalized = ZaloOa::Zbs::SendTemplateService.normalize_phone(phone)
    zbs_contact_inbox = inbox.contact_inboxes.find_by(source_id: "zbs:#{normalized}") if normalized
    return if zbs_contact_inbox.nil?

    user_contact_inbox = inbox.contact_inboxes.find_by(source_id: user_id)
    # First message from this user: the ZBS thread simply becomes theirs.
    return zbs_contact_inbox.update!(source_id: user_id) if user_contact_inbox.nil?

    # The user already chatted under their own contact: fold the ZBS contact and its conversations into it.
    ActiveRecord::Base.transaction do
      ContactMergeAction.new(account: inbox.account, base_contact: zbs_contact_inbox.contact, mergee_contact: user_contact_inbox.contact).perform
      zbs_contact_inbox.conversations.update_all(contact_inbox_id: user_contact_inbox.id) # rubocop:disable Rails/SkipsModelValidations
      zbs_contact_inbox.reload.destroy!
    end
  end
end
