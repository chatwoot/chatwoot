class Instagram::WebhooksBaseService
  attr_reader :channel

  def initialize(channel)
    @channel = channel
  end

  private

  def inbox_channel(_instagram_id)
    @inbox = ::Inbox.find_by(channel: @channel)
  end

  def find_or_create_contact(user)
    @contact_inbox = @inbox.contact_inboxes.where(source_id: user['id']).first
    @contact = @contact_inbox.contact if @contact_inbox

    refresh_contact_profile(user) if @contact && @refresh_contact_profile
    update_instagram_profile_link(user) && return if @contact

    @contact_inbox = @inbox.channel.create_contact_inbox(
      user['id'], user['name']
    )

    @contact = @contact_inbox.contact
    update_instagram_profile_link(user)
    Avatar::AvatarFromUrlJob.perform_later(@contact, user['profile_pic']) if user['profile_pic']
  end

  def update_instagram_profile_link(user)
    return unless user['username']

    attributes = @contact.additional_attributes.to_h.deep_stringify_keys
    instagram_attributes = build_instagram_attributes(user).deep_stringify_keys
    # Keep the contact's other social profiles (Facebook, LinkedIn, ...)
    instagram_attributes['social_profiles'] = attributes['social_profiles'].to_h.merge(instagram_attributes['social_profiles'])
    @contact.update!(additional_attributes: attributes.merge(instagram_attributes))
  end

  # A contact first seen through a comment only has the commenter's username.
  # When their profile is fetched later, replace those placeholders.
  def refresh_contact_profile(user)
    placeholder_names = [user['username'], fallback_contact_name(user['id'])]
    @contact.update!(name: user['name']) if user['name'].present? && placeholder_names.include?(@contact.name)
    Avatar::AvatarFromUrlJob.perform_later(@contact, user['profile_pic']) if user['profile_pic'] && !@contact.avatar.attached?
  end

  def fallback_contact_name(instagram_id)
    "IG User #{instagram_id}"
  end

  def build_instagram_attributes(user)
    attributes = {
      # TODO: Remove this once we show the social_instagram_user_name in the UI instead of the username
      'social_profiles': { 'instagram': user['username'] },
      'social_instagram_user_name': user['username']
    }

    # Add optional attributes if present
    optional_fields = %w[
      follower_count
      is_user_follow_business
      is_business_follow_user
      is_verified_user
    ]

    optional_fields.each do |field|
      next if user[field].nil?

      attributes["social_instagram_#{field}"] = user[field]
    end

    attributes
  end
end
