# Finds or creates the contact that stands for a Zalo OA group chat (GMF). Like Zalo personal groups,
# a group is one contact keyed `group:<group_id>`, so its conversation is listed under group chats.
class ZaloOa::GroupContactService
  pattr_initialize [:inbox!, :group_id!]

  def perform
    source_id = "#{Conversation::GROUP_THREAD_SOURCE_PREFIX}#{group_id}"
    inbox.contact_inboxes.find_by(source_id: source_id) || create_group_contact(source_id)
  end

  # Brings the group contact's name and invite link in line with Zalo after the group changed.
  def refresh
    contact = perform.contact
    contact.update!(contact_attributes.except(:avatar_url)) if info
  end

  private

  def create_group_contact(source_id)
    contact_inbox = ::ContactInboxWithContactBuilder.new(source_id: source_id, inbox: inbox, contact_attributes: contact_attributes).perform
    avatar_url = info&.dig('avatar')
    ::Avatar::AvatarFromUrlJob.perform_later(contact_inbox.contact, avatar_url) if avatar_url.present? && !avatar_url.end_with?('/default')
    contact_inbox
  end

  def contact_attributes
    {
      name: info&.dig('name').presence || ::Zalo::IncomingMessageService::GROUP_FALLBACK_NAME,
      additional_attributes: { 'zalo_group_link' => info&.dig('group_link') }.compact
    }
  end

  def info
    return @info if defined?(@info)

    @info = ZaloOa::Client.group_info(inbox.channel.valid_access_token, group_id)
  rescue ZaloOa::Client::Error => e
    Rails.logger.warn("Zalo OA group lookup failed for #{group_id}: #{e.message}")
    @info = nil
  end
end
