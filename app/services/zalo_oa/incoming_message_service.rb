class ZaloOa::IncomingMessageService
  pattr_initialize [:inbox!, :params!]

  TEXT_EVENTS = %w[user_send_text user_send_link oa_send_text].freeze
  IMAGE_EVENTS = %w[user_send_image user_send_gif user_send_sticker oa_send_image].freeze
  FILE_EVENTS = %w[user_send_file oa_send_file].freeze
  CAPTIONABLE_EVENTS = (IMAGE_EVENTS + FILE_EVENTS).freeze
  NO_CONTENT_EVENTS = %w[user_send_location user_send_audio user_send_video].freeze
  MISSING_ATTACHMENT_NOTE = '📎 Không tải được tệp đính kèm từ Zalo. Xem tệp gốc tại: %<url>s'.freeze

  def perform
    return if user_id.blank? || source_id.blank?
    return if already_imported?

    set_contact
    set_conversation
    ZaloOa::ConsultationWindow.record_inbound(@conversation) if customer_message?
    build_message
    attach_media
    @message.save!
    ZaloOa::RequestInfoJob.perform_later(@conversation.id) if customer_message? && !params[:backfill]
  end

  private

  delegate :channel, to: :inbox

  # An outbound reply with several attachments produces several Zalo ids. SendOnZaloOaService
  # records each one in Redis as it sends, so any echo can be recognised — not just the first,
  # which is the only one stored in source_id.
  def already_imported?
    return true if inbox.messages.exists?(source_id: source_id)

    ::Redis::Alfred.exists?(format(::Redis::Alfred::ZALO_OA_SENT_MESSAGE, inbox_id: inbox.id, zalo_message_id: source_id))
  end

  # Group events (user_send_group_text, oa_send_group_image, ...) carry the same message shapes as
  # one-to-one events, so they are handled under the matching one-to-one name.
  def event_name
    @event_name ||= params[:event_name].to_s.sub('_group_', '_')
  end

  def group_event?
    params[:event_name].to_s.include?('_group_')
  end

  # A customer writing to the OA one-to-one; group chats have no consultation window and no single
  # customer to ask for their details.
  def customer_message?
    !outgoing_event? && !group_event?
  end

  def outgoing_event?
    event_name.start_with?('oa_')
  end

  # The conversation thread is the user (the sender inbound, the recipient on OA-side events), or for
  # a group chat the group, which is always the recipient.
  def user_id
    @user_id ||= (outgoing_event? || group_event? ? params.dig(:recipient, :id) : params.dig(:sender, :id)).to_s
  end

  def source_id
    @source_id ||= params.dig(:message, :msg_id).to_s
  end

  def message_text
    params.dig(:message, :text).to_s
  end

  def attachment_payload
    @attachment_payload ||= params.dig(:message, :attachments)&.first&.dig(:payload) || {}
  end

  def attachment_url
    @attachment_url ||= attachment_payload[:url].to_s
  end

  def set_contact
    @contact_inbox = if group_event?
                       ZaloOa::GroupContactService.new(inbox: inbox, group_id: user_id).perform
                     else
                       ZaloOa::UserContactService.new(inbox: inbox, user_id: user_id).perform
                     end
    @contact = @contact_inbox.contact
  end

  def set_conversation
    @conversation = if inbox.lock_to_single_conversation
                      @contact_inbox.conversations.last
                    else
                      @contact_inbox.conversations.where.not(status: :resolved).last
                    end
    return if @conversation

    @conversation = ::Conversation.create!(
      account_id: inbox.account_id,
      inbox_id: inbox.id,
      contact_id: @contact.id,
      contact_inbox_id: @contact_inbox.id
    )
  end

  def build_message
    @message = @conversation.messages.build(
      account_id: inbox.account_id,
      inbox_id: inbox.id,
      message_type: outgoing_event? ? :outgoing : :incoming,
      sender: outgoing_event? ? nil : @contact,
      content: group_event? && !outgoing_event? ? with_member_name(message_content) : message_content,
      source_id: source_id,
      content_attributes: content_attributes
    )
  end

  def message_content
    return message_text.presence || attachment_url if TEXT_EVENTS.include?(event_name)
    if CAPTIONABLE_EVENTS.include?(event_name)
      return message_text.presence if message_text.present?
      return nil if attachment_url.present?

      return "[#{event_name}]"
    end
    return location_content if event_name == 'user_send_location'
    return nil if NO_CONTENT_EVENTS.include?(event_name) && attachment_url.present?

    "[#{event_name.presence || 'unknown'}] #{message_text}".strip
  end

  # Every message in a group lands under the single group contact, so name who is speaking.
  def with_member_name(content)
    ["**#{ZaloOa::GroupMembers.name_for(inbox, params.dig(:sender, :id))}:**", content.presence].compact.join("\n")
  end

  def location_content
    coordinates = attachment_payload[:coordinates] || {}
    latitude = coordinates[:latitude]
    longitude = coordinates[:longitude]
    return "📍 Vị trí: https://www.google.com/maps?q=#{latitude},#{longitude}" if latitude.present? && longitude.present?

    '📍 Vị trí'
  end

  def content_attributes
    quoted = params.dig(:message, :quote_msg_id)
    quoted.present? ? { in_reply_to_external_id: quoted.to_s } : {}
  end

  def attach_media
    return attach_location if event_name == 'user_send_location'
    return if attachment_url.blank? || !attachment_url.match?(%r{\Ahttps?://}i)

    file = Down.download(attachment_url, max_size: 40.megabytes, open_timeout: 10, read_timeout: 30)
    @message.attachments.new(
      account_id: inbox.account_id,
      file_type: media_file_type,
      file: { io: file, filename: media_filename(file), content_type: file.content_type }
    )
  rescue Down::Error => e
    Rails.logger.warn("Zalo OA attachment download failed for #{source_id}: #{e.message}")
    note_missing_attachment
  end

  # An expired link, a timeout or an oversized file must not cost the whole message: Zalo never
  # resends it, so keep what the customer wrote and leave the agent the original link.
  def note_missing_attachment
    @message.content = [@message.content.presence, format(MISSING_ATTACHMENT_NOTE, url: attachment_url)].compact.join("\n")
  end

  def media_file_type
    return :image if IMAGE_EVENTS.include?(event_name)
    return :audio if event_name == 'user_send_audio'
    return :video if event_name == 'user_send_video'

    :file
  end

  def media_filename(file)
    attachment_payload[:name].presence || file.original_filename.presence || "zalo-#{source_id}"
  end

  def attach_location
    coordinates = attachment_payload[:coordinates] || {}
    return if coordinates[:latitude].blank? || coordinates[:longitude].blank?

    @message.attachments.new(
      account_id: inbox.account_id,
      file_type: :location,
      coordinates_lat: coordinates[:latitude],
      coordinates_long: coordinates[:longitude],
      fallback_title: message_text
    )
  end
end
