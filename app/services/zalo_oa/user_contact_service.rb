# Finds or creates the contact for a Zalo user of this OA. A user new to us gets their Zalo profile:
# name and avatar, any ZBS messages already sent to the phone they shared with the OA, their follow
# status and the OA tags they carry.
class ZaloOa::UserContactService
  pattr_initialize [:inbox!, :user_id!]

  def perform
    new_user = !inbox.contact_inboxes.exists?(source_id: user_id)
    link_zbs_messages if new_user
    contact_inbox = ::ContactInboxWithContactBuilder.new(source_id: user_id, inbox: inbox, contact_attributes: contact_attributes).perform
    contact = contact_inbox.contact
    ::Avatar::AvatarFromUrlJob.perform_later(contact, profile[:avatar_url]) if profile&.dig(:avatar_url).present? && !contact.avatar.attached?
    import_oa_state(contact) if new_user && profile
    contact_inbox
  end

  private

  def profile
    return @profile if defined?(@profile)

    @profile = ZaloOa::Client.fetch_user_profile(inbox.channel.valid_access_token, user_id)
  rescue ZaloOa::Client::Error => e
    Rails.logger.warn("Zalo OA user profile lookup failed for #{user_id}: #{e.message}")
    @profile = nil
  end

  def contact_attributes
    { name: profile&.dig(:name).presence || "Zalo User #{user_id}", avatar_url: profile&.dig(:avatar_url).presence }.compact
  end

  # A customer replying to a ZBS template can be new to us under their Zalo user id. When they have
  # shared their phone with the OA, the reply joins the conversation the template was sent in.
  def link_zbs_messages
    phone = profile&.dig(:phone)
    ZaloOa::Zbs::ReplyLinker.new(inbox: inbox, user_id: user_id, phone: phone).perform if phone.present?
  end

  def import_oa_state(contact)
    sync = ZaloOa::FollowerSync.new(inbox: inbox, contact: contact)
    sync.record_follow(following: profile[:follower]) unless profile[:follower].nil?
    sync.add_tags(profile[:tags])
  end
end
