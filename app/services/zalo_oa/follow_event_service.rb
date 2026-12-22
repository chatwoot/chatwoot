# Handles Zalo OA follower webhooks: follow/unfollow, and tags added to or removed from users through
# the OA Open API (by miConnect or by another app the OA authorized).
class ZaloOa::FollowEventService
  pattr_initialize [:inbox!, :params!]

  def perform
    case params[:event_name]
    when 'follow' then record_follow(true)
    when 'unfollow' then record_follow(false)
    when 'add_user_to_tag' then tagged_contacts.each { |sync| sync.add_tags([params.dig(:tag, :name)]) }
    when 'remove_user_from_tag' then tagged_contacts.each { |sync| sync.remove_tags([params.dig(:tag, :name)]) }
    end
  end

  private

  # A follow creates the contact so the business sees new followers; an unfollow only updates a known one.
  def record_follow(following)
    user_id = params.dig(:follower, :id).to_s
    contact_inbox = if following
                      ZaloOa::UserContactService.new(inbox: inbox, user_id: user_id).perform
                    else
                      inbox.contact_inboxes.find_by(source_id: user_id)
                    end
    return if contact_inbox.nil?

    ZaloOa::FollowerSync.new(inbox: inbox, contact: contact_inbox.contact)
                        .record_follow(following: following, source: params[:source], changed_at: Time.zone.at(params[:timestamp].to_i / 1000))
  end

  def tagged_contacts
    inbox.contact_inboxes.where(source_id: Array(params.dig(:tag, :user_ids)).map(&:to_s)).includes(:contact).map do |contact_inbox|
      ZaloOa::FollowerSync.new(inbox: inbox, contact: contact_inbox.contact)
    end
  end
end
