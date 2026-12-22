# Mirrors labels an agent adds to or removes from a contact onto the contact's Zalo OA follower tags,
# for every Zalo OA inbox the contact chats through (contacts only known by phone have no Zalo user id).
class ZaloOa::TagSyncJob < ApplicationJob
  queue_as :low

  def perform(contact, added, removed)
    contact.contact_inboxes.includes(:inbox).where(inboxes: { channel_type: 'Channel::ZaloOa' })
           .where.not('contact_inboxes.source_id LIKE ?', 'zbs:%').find_each do |contact_inbox|
      access_token = contact_inbox.inbox.channel.valid_access_token
      added.each { |label| sync(contact_inbox) { ZaloOa::Client.tag_follower(access_token, contact_inbox.source_id, tag_name(contact, label)) } }
      removed.each { |label| sync(contact_inbox) { ZaloOa::Client.untag_follower(access_token, contact_inbox.source_id, tag_name(contact, label)) } }
    end
  end

  private

  # A label imported from an OA tag goes back under the tag's original name ("Khách VIP", not "khách_vip").
  def tag_name(contact, label)
    contact.additional_attributes.dig(ZaloOa::FollowerSync::TAG_NAMES_KEY, label) || label
  end

  def sync(contact_inbox)
    yield
  rescue ZaloOa::Client::Error => e
    Rails.logger.warn("Zalo OA tag sync failed for contact inbox #{contact_inbox.id}: #{e.message}")
  end
end
