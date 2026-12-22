# Display names of members speaking in a Zalo OA group chat. Members are not contacts of their own,
# so a known contact's name is used, then the Zalo profile (cached), then a placeholder.
module ZaloOa::GroupMembers
  def self.name_for(inbox, user_id)
    known = inbox.contact_inboxes.find_by(source_id: user_id.to_s)&.contact&.name
    known.presence || Rails.cache.fetch("zalo_oa:group_member:#{inbox.id}:#{user_id}", expires_in: 1.day) { profile_name(inbox, user_id) }
  end

  def self.profile_name(inbox, user_id)
    ZaloOa::Client.fetch_user_profile(inbox.channel.valid_access_token, user_id)&.dig(:name).presence || "Zalo User #{user_id}"
  rescue ZaloOa::Client::Error
    "Zalo User #{user_id}"
  end
end
